// SPDX-License-Identifier: GPL-3.0-only
#include "useravatar.hpp"

#include <qdbusconnection.h>
#include <qdbusextratypes.h>
#include <qdbusmessage.h>
#include <qdbuspendingcall.h>
#include <qdbusreply.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qfilesystemwatcher.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qloggingcategory.h>
#include <qstandardpaths.h>
#include <qtemporaryfile.h>
#include <qtimer.h>
#include <qurl.h>

#include <sys/stat.h>
#include <unistd.h>

#include <cstdio>
#include <memory>
#include <utility>

namespace caelestia::services {

namespace {

Q_LOGGING_CATEGORY(lcUserAvatar, "caelestia.services.useravatar", QtInfoMsg)

constexpr auto kAccountsService = "org.freedesktop.Accounts";
constexpr auto kAccountsUserInterface = "org.freedesktop.Accounts.User";
constexpr auto kPropertiesInterface = "org.freedesktop.DBus.Properties";
constexpr int kRefreshDebounceMs = 50;
constexpr qint64 kCopyBufferBytes = 65536;
constexpr qint64 kMaxAccountsIconBytes = 1024LL * 1024LL;
constexpr int kAccountsIconMaxDim = 512;
constexpr int kFallbackJpegQuality = 90;
constexpr mode_t kFaceFileMode = 0644;

bool isReadableFile(const QString& filePath) {
    if (filePath.isEmpty())
        return false;
    const QFileInfo info(filePath);
    return info.exists() && info.isFile() && info.isReadable();
}

using FileStamp = UserAvatar::FileStamp;
using SymlinkPolicy = UserAvatar::SymlinkPolicy;
using TimestampPolicy = UserAvatar::TimestampPolicy;

FileStamp fileStampFor(const QString& filePath) {
    if (filePath.isEmpty())
        return {};
    struct stat st{};
    if (::stat(QFile::encodeName(filePath).constData(), &st) != 0 || !S_ISREG(st.st_mode))
        return {};
    return {
        .size = static_cast<qint64>(st.st_size),
        .mtimeSec = static_cast<qint64>(st.st_mtim.tv_sec),
        .mtimeNsec = static_cast<qint64>(st.st_mtim.tv_nsec),
        .inode = static_cast<quint64>(st.st_ino),
    };
}

QString toLocalPath(const QString& source) {
    const QUrl url = QUrl::fromUserInput(source);
    if (url.isLocalFile())
        return url.toLocalFile();
    return source;
}

bool isSameFile(const QString& a, const QString& b) {
    const QFileInfo infoA(a);
    const QFileInfo infoB(b);
    const QString canonA = infoA.canonicalFilePath();
    const QString canonB = infoB.canonicalFilePath();
    return !canonA.isEmpty() && canonA == canonB;
}

bool isNewer(const FileStamp& a, const FileStamp& b) {
    if (a.mtimeSec != b.mtimeSec)
        return a.mtimeSec > b.mtimeSec;
    return a.mtimeNsec > b.mtimeNsec;
}

bool stampDiffers(const FileStamp& a, const FileStamp& b) {
    return a.size != b.size || a.mtimeSec != b.mtimeSec || a.mtimeNsec != b.mtimeNsec || a.inode != b.inode;
}

QString avatarTempDir() {
    QString tempDir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (tempDir.isEmpty())
        tempDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    return tempDir;
}

bool saveScaledIcon(const QString& localPath, QTemporaryFile& tmp, const char* format, int quality = -1) {
    if (!tmp.open())
        return false;

    QImageReader reader(localPath);
    reader.setAutoTransform(true);
    const QSize origSize = reader.size();
    if (origSize.isValid() && (origSize.width() > kAccountsIconMaxDim || origSize.height() > kAccountsIconMaxDim))
        reader.setScaledSize(origSize.scaled(kAccountsIconMaxDim, kAccountsIconMaxDim, Qt::KeepAspectRatio));

    const QImage image = reader.read();
    if (image.isNull())
        return false;

    if (!image.save(&tmp, format, quality) || tmp.size() > kMaxAccountsIconBytes || !tmp.flush())
        return false;

    (void)::fchmod(tmp.handle(), kFaceFileMode);
    return true;
}

// Writes to a sibling temp file and renames over targetPath so POSIX rename(2)
// replaces any symlink atomically instead of following it (unlike QSaveFile).
bool copyFileAtomically(const QString& sourcePath, const QString& targetPath, TimestampPolicy timestampPolicy) {
    QFile src(sourcePath);
    if (!src.open(QIODevice::ReadOnly)) {
        qCWarning(lcUserAvatar) << "Failed to open avatar source for reading:" << sourcePath << src.errorString();
        return false;
    }

    const QString targetDir = QFileInfo(targetPath).absolutePath();
    QTemporaryFile tmp(targetDir + QStringLiteral("/.face.tmp.XXXXXX"));
    tmp.setAutoRemove(false);
    if (!tmp.open()) {
        qCWarning(lcUserAvatar) << "Failed to create temporary avatar file in:" << targetDir << tmp.errorString();
        return false;
    }
    const QString tmpPath = tmp.fileName();

    QByteArray buffer;
    buffer.resize(static_cast<qsizetype>(kCopyBufferBytes));
    while (!src.atEnd()) {
        const qint64 bytesRead = src.read(buffer.data(), buffer.size());
        if (bytesRead < 0) {
            qCWarning(lcUserAvatar) << "Failed reading avatar source:" << sourcePath << src.errorString();
            tmp.close();
            QFile::remove(tmpPath);
            return false;
        }
        if (bytesRead == 0)
            break;
        if (tmp.write(buffer.constData(), bytesRead) != bytesRead) {
            qCWarning(lcUserAvatar) << "Failed writing temporary avatar file:" << tmpPath << tmp.errorString();
            tmp.close();
            QFile::remove(tmpPath);
            return false;
        }
    }

    if (!tmp.flush()) {
        qCWarning(lcUserAvatar) << "Failed flushing temporary avatar file:" << tmpPath << tmp.errorString();
        tmp.close();
        QFile::remove(tmpPath);
        return false;
    }

    if (::fchmod(tmp.handle(), kFaceFileMode) != 0)
        qCWarning(lcUserAvatar) << "Failed setting permissions on temporary avatar file:" << tmpPath;

    if (timestampPolicy == TimestampPolicy::Preserve) {
        struct stat srcSt{};
        if (::fstat(src.handle(), &srcSt) == 0) {
            const struct timespec times[2] = { srcSt.st_atim, srcSt.st_mtim };
            (void)::futimens(tmp.handle(), times);
        }
    }

    tmp.close();

    if (::rename(QFile::encodeName(tmpPath).constData(), QFile::encodeName(targetPath).constData()) != 0) {
        qCWarning(lcUserAvatar) << "Failed renaming avatar file into place:" << targetPath;
        QFile::remove(tmpPath);
        return false;
    }
    return true;
}

} // namespace

// accounts-daemon rejects icons larger than 1 MiB, so downscale oversized picks
// during decode into a temp file with a matching extension.
QString UserAvatar::prepareAccountsIconPath(const QString& localPath, QString* outTempPath) {
    if (QFileInfo(localPath).size() <= kMaxAccountsIconBytes)
        return localPath;

    const QString tempDir = avatarTempDir();
    if (tempDir.isEmpty() || !QDir().mkpath(tempDir))
        return localPath;

    auto pngTmp = std::make_unique<QTemporaryFile>(tempDir + QStringLiteral("/caelestia-avatar-XXXXXX.png"));
    pngTmp->setAutoRemove(false);
    if (saveScaledIcon(localPath, *pngTmp, "PNG")) {
        const QString path = pngTmp->fileName();
        if (outTempPath)
            *outTempPath = path;
        return path;
    }
    QFile::remove(pngTmp->fileName());

    auto jpgTmp = std::make_unique<QTemporaryFile>(tempDir + QStringLiteral("/caelestia-avatar-XXXXXX.jpg"));
    jpgTmp->setAutoRemove(false);
    if (saveScaledIcon(localPath, *jpgTmp, "JPEG", kFallbackJpegQuality)) {
        const QString path = jpgTmp->fileName();
        if (outTempPath)
            *outTempPath = path;
        return path;
    }
    QFile::remove(jpgTmp->fileName());
    return localPath;
}

bool UserAvatar::writeFaceFile(
    const QString& sourcePath, const QString& faceFile, SymlinkPolicy symlinkPolicy, TimestampPolicy timestampPolicy) {
    if (!isReadableFile(sourcePath))
        return false;
    if (isSameFile(sourcePath, faceFile))
        return true;

    struct stat st{};
    if (::lstat(QFile::encodeName(faceFile).constData(), &st) == 0 && S_ISLNK(st.st_mode)) {
        if (symlinkPolicy == SymlinkPolicy::Preserve)
            return true;
    }

    return copyFileAtomically(sourcePath, faceFile, timestampPolicy);
}

UserAvatar::UserAvatar(QObject* parent)
    : UserAvatar(QDir::homePath() + QStringLiteral("/.face"), parent) {
    m_userObjectPath = QStringLiteral("/org/freedesktop/Accounts/User%1").arg(static_cast<qulonglong>(::getuid()));
    QDBusConnection::systemBus().connect(QLatin1String(kAccountsService), m_userObjectPath,
        QLatin1String(kAccountsUserInterface), QStringLiteral("Changed"), this, SLOT(onAccountsChanged()));
    fetchIconFileAsync(false);
}

UserAvatar::UserAvatar(QString faceFile, QObject* parent)
    : QObject(parent)
    , m_faceFile(std::move(faceFile))
    , m_watcher(new QFileSystemWatcher(this))
    , m_refreshTimer(new QTimer(this)) {
    m_refreshTimer->setSingleShot(true);
    m_refreshTimer->setInterval(kRefreshDebounceMs);

    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, &UserAvatar::onWatchedFileChanged);
    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, &UserAvatar::onWatchedDirChanged);
    connect(m_refreshTimer, &QTimer::timeout, this, &UserAvatar::refreshState);

    if (isReadableFile(m_faceFile))
        m_path = m_faceFile;

    syncWatches();
}

UserAvatar::~UserAvatar() {
    if (!m_inFlightTempIconPath.isEmpty())
        QFile::remove(m_inFlightTempIconPath);
}

QString UserAvatar::path() const {
    return m_path;
}

int UserAvatar::revision() const {
    return m_revision;
}

void UserAvatar::onAccountsChanged() {
    fetchIconFileAsync(true);
}

void UserAvatar::fetchIconFileAsync(bool allowBump) {
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QLatin1String(kAccountsService), m_userObjectPath, QLatin1String(kPropertiesInterface), QStringLiteral("Get"));
    msg << QLatin1String(kAccountsUserInterface) << QStringLiteral("IconFile");

    const QDBusPendingCall call = QDBusConnection::systemBus().asyncCall(msg);
    const auto* const watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, allowBump](QDBusPendingCallWatcher* w) {
        w->deleteLater();
        const QDBusReply<QDBusVariant> reply = *w;
        if (!reply.isValid()) {
            qCDebug(lcUserAvatar) << "AccountsService IconFile unavailable:" << reply.error().message();
            return;
        }

        const QString iconFile = reply.value().variant().toString().trimmed();
        applyAccountsIcon(iconFile, allowBump);
    });
    // NOLINTNEXTLINE(clang-analyzer-cplusplus.NewDeleteLeaks): the watcher is parented to this object.
}

void UserAvatar::applyAccountsIcon(QString iconFile, bool syncAndBump) {
    const bool sameAccountsPath = iconFile == m_accountsIconFile;
    const FileStamp stamp = fileStampFor(iconFile);
    const bool changed = !sameAccountsPath || stampDiffers(stamp, m_accountsStamp);

    m_accountsIconFile = std::move(iconFile);
    m_accountsStamp = stamp;

    if (syncAndBump) {
        if (!changed)
            return;
        if (!m_accountsIconFile.isEmpty())
            m_syncFaceFromAccounts = true;
        if (sameAccountsPath && !m_accountsIconFile.isEmpty() && m_path == m_accountsIconFile)
            m_activePathTouched = true;
        m_refreshTimer->start();
        return;
    }
    if (!m_accountsIconFile.isEmpty() && !isReadableFile(m_faceFile))
        m_syncFaceFromAccounts = true;
    refreshState();
}

void UserAvatar::onWatchedFileChanged(const QString& changedPath) {
    if (changedPath == m_path)
        m_activePathTouched = true;
    if (changedPath == m_accountsIconFile && m_accountsIconFile != m_faceFile)
        m_syncFaceFromAccounts = true;
    m_refreshTimer->start();
}

void UserAvatar::onWatchedDirChanged() {
    if (isReadableFile(m_faceFile))
        m_refreshTimer->start();
}

void UserAvatar::refreshState() {
    const bool accountsReadable = isReadableFile(m_accountsIconFile);
    const bool syncFace = m_syncFaceFromAccounts;
    m_syncFaceFromAccounts = false;

    if (syncFace && accountsReadable) {
        m_accountsStamp = fileStampFor(m_accountsIconFile);
        if (!writeFaceFile(m_accountsIconFile, m_faceFile, SymlinkPolicy::Preserve, TimestampPolicy::Preserve))
            qCWarning(lcUserAvatar) << "Failed syncing AccountsService avatar to ~/.face";
    }

    const bool faceReadable = isReadableFile(m_faceFile);
    QString nextPath;
    if (accountsReadable && faceReadable) {
        const bool preferFace = !isSameFile(m_accountsIconFile, m_faceFile) &&
                                isNewer(fileStampFor(m_faceFile), fileStampFor(m_accountsIconFile));
        nextPath = preferFace ? m_faceFile : m_accountsIconFile;
    } else if (accountsReadable) {
        nextPath = m_accountsIconFile;
    } else if (faceReadable) {
        nextPath = m_faceFile;
    }

    const bool activeTouched = m_activePathTouched;
    m_activePathTouched = false;

    syncWatches();

    if (nextPath != m_path) {
        m_path = std::move(nextPath);
        emit pathChanged();
        return;
    }

    if (activeTouched && !m_path.isEmpty()) {
        ++m_revision;
        emit revisionChanged();
    }
}

void UserAvatar::syncWatches() {
    QStringList desiredFiles;
    QStringList desiredDirs;

    if (isReadableFile(m_faceFile))
        desiredFiles.append(m_faceFile);
    else
        desiredDirs.append(QFileInfo(m_faceFile).absolutePath());

    if (isReadableFile(m_accountsIconFile) && m_accountsIconFile != m_faceFile)
        desiredFiles.append(m_accountsIconFile);

    const QStringList currentFiles = m_watcher->files();
    for (const QString& existing : currentFiles) {
        if (!desiredFiles.contains(existing))
            m_watcher->removePath(existing);
    }
    for (const QString& target : desiredFiles) {
        if (!currentFiles.contains(target))
            m_watcher->addPath(target);
    }

    const QStringList currentDirs = m_watcher->directories();
    for (const QString& existing : currentDirs) {
        if (!desiredDirs.contains(existing))
            m_watcher->removePath(existing);
    }
    for (const QString& target : desiredDirs) {
        if (!currentDirs.contains(target))
            m_watcher->addPath(target);
    }
}

int UserAvatar::setAvatar(const QString& source) {
    const int requestId = ++m_nextRequestId;
    const QString localPath = toLocalPath(source);
    if (m_setInFlight || localPath.isEmpty() || !isReadableFile(localPath)) {
        QTimer::singleShot(0, this, [this, requestId, source] {
            emit avatarUpdateFinished(requestId, false, source);
        });
        return requestId;
    }

    m_setInFlight = true;
    m_inFlightTempIconPath.clear();
    const QString dbusIconPath = prepareAccountsIconPath(localPath, &m_inFlightTempIconPath);
    QDBusMessage msg = QDBusMessage::createMethodCall(QLatin1String(kAccountsService), m_userObjectPath,
        QLatin1String(kAccountsUserInterface), QStringLiteral("SetIconFile"));
    msg << dbusIconPath;

    const QDBusPendingCall call = QDBusConnection::systemBus().asyncCall(msg);
    const auto* const watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
        [this, requestId, source, localPath](QDBusPendingCallWatcher* w) {
            w->deleteLater();
            if (!m_inFlightTempIconPath.isEmpty()) {
                QFile::remove(m_inFlightTempIconPath);
                m_inFlightTempIconPath.clear();
            }
            const QDBusReply<void> reply = *w;
            if (reply.isValid()) {
                fetchIconFileAsync(true);
                finishSetAvatar(requestId, true, source);
                return;
            }

            qCInfo(lcUserAvatar) << "SetIconFile failed, falling back to ~/.face:" << reply.error().message();
            const bool ok = writeFaceFile(localPath, m_faceFile, SymlinkPolicy::Replace);
            if (ok && m_path == m_faceFile)
                m_activePathTouched = true;
            m_refreshTimer->start();
            finishSetAvatar(requestId, ok, source);
        });
    return requestId;
    // NOLINTNEXTLINE(clang-analyzer-cplusplus.NewDeleteLeaks): the watcher is parented to this object.
}

void UserAvatar::finishSetAvatar(int requestId, bool ok, const QString& source) {
    m_setInFlight = false;
    emit avatarUpdateFinished(requestId, ok, source);
}

} // namespace caelestia::services
