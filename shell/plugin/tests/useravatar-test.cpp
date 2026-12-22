// SPDX-License-Identifier: GPL-3.0-only
#include <qfile.h>
#include <qfileinfo.h>
#include <qimage.h>
#include <qsignalspy.h>
#include <qtemporarydir.h>
#include <qtest.h>

#include "useravatar.hpp"

using caelestia::services::UserAvatar;
using SymlinkPolicy = UserAvatar::SymlinkPolicy;

namespace {

bool writeBytes(const QString& path, const QByteArray& bytes) {
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return false;
    return file.write(bytes) == bytes.size();
}

QByteArray readBytes(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return file.readAll();
}

class UserAvatarTest : public QObject {
    Q_OBJECT

private slots:
    static void preservesSymlinkWhenNotReplacing();
    static void replacesSymlinkAtomicallyWithoutFollowingTarget();
    static void copiesRegularFileWithReadableMode();
    static void skipsSelfCopyAndRejectsMissingSource();
    static void detectsExternalFaceCreationAndUpdate();
    static void rejectsInvalidSourceWithMatchingRequestId();
    static void syncsAccountsIconToDetachedFaceWithoutRevertingDirectEdit();
    static void syncsAccountsIconPreservesSymlink();
    static void populatesMissingFaceFromAccountsOnStartup();
    static void syncsWhenWatchedAccountsIconChangesOnDisk();
    static void ignoresUnrelatedAccountsChangedSignal();
    static void prefersNewerDetachedFaceOverAccountsIcon();
    static void downscalesOversizedAccountsIconWithMatchingExtension();
};

void UserAvatarTest::preservesSymlinkWhenNotReplacing() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString src = dir.filePath(QStringLiteral("src.png"));
    const QString target = dir.filePath(QStringLiteral("target.png"));
    const QString link = dir.filePath(QStringLiteral(".face"));

    QVERIFY(writeBytes(src, "NEW"));
    QVERIFY(writeBytes(target, "ORIG"));
    QVERIFY(QFile::link(target, link));

    QVERIFY(UserAvatar::writeFaceFile(src, link, SymlinkPolicy::Preserve));
    QVERIFY(QFileInfo(link).isSymLink());
    QCOMPARE(readBytes(target), QByteArray("ORIG"));
}

void UserAvatarTest::replacesSymlinkAtomicallyWithoutFollowingTarget() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString src = dir.filePath(QStringLiteral("src.png"));
    const QString target = dir.filePath(QStringLiteral("target.png"));
    const QString link = dir.filePath(QStringLiteral(".face"));

    QVERIFY(writeBytes(src, "NEW"));
    QVERIFY(writeBytes(target, "ORIG"));
    QVERIFY(QFile::link(target, link));

    QVERIFY(UserAvatar::writeFaceFile(src, link, SymlinkPolicy::Replace));
    QVERIFY(!QFileInfo(link).isSymLink());
    QCOMPARE(readBytes(link), QByteArray("NEW"));
    QCOMPARE(readBytes(target), QByteArray("ORIG"));
}

void UserAvatarTest::copiesRegularFileWithReadableMode() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString src = dir.filePath(QStringLiteral("my pic#1.png"));
    const QString dst = dir.filePath(QStringLiteral(".face"));

    QVERIFY(writeBytes(src, "AVATAR"));
    QVERIFY(UserAvatar::writeFaceFile(src, dst, SymlinkPolicy::Preserve));
    QCOMPARE(readBytes(dst), QByteArray("AVATAR"));

    const auto perms = QFileInfo(dst).permissions();
    QVERIFY(perms & QFileDevice::ReadOwner);
    QVERIFY(perms & QFileDevice::WriteOwner);
    QVERIFY(perms & QFileDevice::ReadGroup);
    QVERIFY(perms & QFileDevice::ReadOther);
}

void UserAvatarTest::skipsSelfCopyAndRejectsMissingSource() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString same = dir.filePath(QStringLiteral(".face"));
    QVERIFY(writeBytes(same, "KEEP"));
    QVERIFY(UserAvatar::writeFaceFile(same, same, SymlinkPolicy::Replace));
    QCOMPARE(readBytes(same), QByteArray("KEEP"));

    const QString missing = dir.filePath(QStringLiteral("missing.png"));
    QVERIFY(!UserAvatar::writeFaceFile(missing, same, SymlinkPolicy::Replace));
    QCOMPARE(readBytes(same), QByteArray("KEEP"));
}

void UserAvatarTest::detectsExternalFaceCreationAndUpdate() {
    const QTemporaryDir home;
    QVERIFY(home.isValid());

    const QString facePath = home.filePath(QStringLiteral(".face"));
    UserAvatar avatar(facePath, nullptr);
    QCOMPARE(avatar.path(), QString());

    const QSignalSpy pathSpy(&avatar, &UserAvatar::pathChanged);
    const QSignalSpy revSpy(&avatar, &UserAvatar::revisionChanged);

    QVERIFY(writeBytes(facePath, "FIRST"));
    QTRY_COMPARE(avatar.path(), facePath);
    QCOMPARE(pathSpy.size(), 1);
    QCOMPARE(revSpy.size(), 0);

    const QString staged = home.filePath(QStringLiteral(".face.new"));
    QVERIFY(writeBytes(staged, "SECOND"));
    QVERIFY(UserAvatar::writeFaceFile(staged, facePath, SymlinkPolicy::Replace));
    QTRY_VERIFY(!revSpy.empty());
}

void UserAvatarTest::rejectsInvalidSourceWithMatchingRequestId() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString facePath = dir.filePath(QStringLiteral(".face"));
    UserAvatar avatar(facePath, nullptr);
    const QSignalSpy doneSpy(&avatar, &UserAvatar::avatarUpdateFinished);

    const QString missing = dir.filePath(QStringLiteral("missing.png"));
    const int reqId = avatar.setAvatar(missing);
    QVERIFY(reqId > 0);
    QTRY_COMPARE(doneSpy.size(), 1);
    QCOMPARE(doneSpy.at(0).at(0).toInt(), reqId);
    QCOMPARE(doneSpy.at(0).at(1).toBool(), false);
    QCOMPARE(doneSpy.at(0).at(2).toString(), missing);
}

void UserAvatarTest::syncsAccountsIconToDetachedFaceWithoutRevertingDirectEdit() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString facePath = dir.filePath(QStringLiteral(".face"));
    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    QVERIFY(writeBytes(facePath, "OLD"));
    QVERIFY(writeBytes(accountsIcon, "KDE_NEW"));

    UserAvatar avatar(facePath, nullptr);
    const QSignalSpy pathSpy(&avatar, &UserAvatar::pathChanged);

    avatar.applyAccountsIcon(accountsIcon, true);
    QTRY_COMPARE(avatar.path(), accountsIcon);
    QCOMPARE(pathSpy.size(), 1);
    QVERIFY(!QFileInfo(facePath).isSymLink());
    QCOMPARE(readBytes(facePath), QByteArray("KDE_NEW"));

    const QString staged = dir.filePath(QStringLiteral(".face.custom"));
    QVERIFY(writeBytes(staged, "CUSTOM"));
    QVERIFY(UserAvatar::writeFaceFile(staged, facePath, SymlinkPolicy::Replace));
    QTest::qWait(150);
    QCOMPARE(readBytes(facePath), QByteArray("CUSTOM"));
}

void UserAvatarTest::syncsAccountsIconPreservesSymlink() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString target = dir.filePath(QStringLiteral("target.png"));
    const QString link = dir.filePath(QStringLiteral(".face"));
    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    QVERIFY(writeBytes(target, "ORIG"));
    QVERIFY(writeBytes(accountsIcon, "KDE_NEW"));
    QVERIFY(QFile::link(target, link));

    UserAvatar avatar(link, nullptr);
    avatar.applyAccountsIcon(accountsIcon, true);
    QTRY_COMPARE(avatar.path(), accountsIcon);
    QVERIFY(QFileInfo(link).isSymLink());
    QCOMPARE(readBytes(target), QByteArray("ORIG"));
}

void UserAvatarTest::populatesMissingFaceFromAccountsOnStartup() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString facePath = dir.filePath(QStringLiteral(".face"));
    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    QVERIFY(writeBytes(accountsIcon, "KDE_INIT"));

    UserAvatar avatar(facePath, nullptr);
    avatar.applyAccountsIcon(accountsIcon, false);
    QCOMPARE(avatar.path(), accountsIcon);
    QCOMPARE(readBytes(facePath), QByteArray("KDE_INIT"));
}

void UserAvatarTest::syncsWhenWatchedAccountsIconChangesOnDisk() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString facePath = dir.filePath(QStringLiteral(".face"));
    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    QVERIFY(writeBytes(facePath, "OLD"));
    QVERIFY(writeBytes(accountsIcon, "KDE_V1"));

    UserAvatar avatar(facePath, nullptr);
    avatar.applyAccountsIcon(accountsIcon, false);
    QCOMPARE(avatar.path(), accountsIcon);

    const QSignalSpy revSpy(&avatar, &UserAvatar::revisionChanged);
    const QString staged = dir.filePath(QStringLiteral("accounts-icon.new"));
    QVERIFY(writeBytes(staged, "KDE_V2"));
    QVERIFY(UserAvatar::writeFaceFile(staged, accountsIcon, SymlinkPolicy::Replace));
    QTRY_VERIFY(!revSpy.empty());
    QCOMPARE(readBytes(facePath), QByteArray("KDE_V2"));
}

void UserAvatarTest::ignoresUnrelatedAccountsChangedSignal() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString facePath = dir.filePath(QStringLiteral(".face"));
    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    QVERIFY(writeBytes(facePath, "CUSTOM_1"));
    QVERIFY(writeBytes(accountsIcon, "KDE_V1"));

    UserAvatar avatar(facePath, nullptr);
    avatar.applyAccountsIcon(accountsIcon, false);
    QCOMPARE(avatar.path(), accountsIcon);

    const QString staged = dir.filePath(QStringLiteral(".face.custom"));
    QVERIFY(writeBytes(staged, "CUSTOM_2"));
    QVERIFY(UserAvatar::writeFaceFile(staged, facePath, SymlinkPolicy::Replace));

    const QSignalSpy revSpy(&avatar, &UserAvatar::revisionChanged);
    avatar.applyAccountsIcon(accountsIcon, true);
    QTest::qWait(150);
    QVERIFY(revSpy.empty());
    QCOMPARE(readBytes(facePath), QByteArray("CUSTOM_2"));
}

void UserAvatarTest::prefersNewerDetachedFaceOverAccountsIcon() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString accountsIcon = dir.filePath(QStringLiteral("accounts-icon"));
    const QString facePath = dir.filePath(QStringLiteral(".face"));
    QVERIFY(writeBytes(accountsIcon, "OLD_KDE"));
    QTest::qWait(20);
    QVERIFY(writeBytes(facePath, "NEW_FALLBACK"));

    UserAvatar avatar(facePath, nullptr);
    avatar.applyAccountsIcon(accountsIcon, false);
    QCOMPARE(avatar.path(), facePath);
    QCOMPARE(readBytes(facePath), QByteArray("NEW_FALLBACK"));
}

void UserAvatarTest::downscalesOversizedAccountsIconWithMatchingExtension() {
    const QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString bigPng = dir.filePath(QStringLiteral("big.png"));
    QImage noise(1024, 1024, QImage::Format_RGB32);
    quint32 state = 0x12345678U;
    for (int y = 0; y < noise.height(); ++y) {
        auto* row = reinterpret_cast<QRgb*>(noise.scanLine(y));
        for (int x = 0; x < noise.width(); ++x) {
            state = state * 1664525U + 1013904223U;
            const int r = static_cast<int>((state >> 16) & 0xFFU);
            state = state * 1664525U + 1013904223U;
            const int g = static_cast<int>((state >> 16) & 0xFFU);
            state = state * 1664525U + 1013904223U;
            const int b = static_cast<int>((state >> 16) & 0xFFU);
            row[x] = qRgb(r, g, b);
        }
    }
    QVERIFY(noise.save(bigPng, "PNG"));
    QVERIFY(QFileInfo(bigPng).size() > 1024LL * 1024LL);

    QString tempPath;
    const QString outPath = UserAvatar::prepareAccountsIconPath(bigPng, &tempPath);
    QVERIFY(!tempPath.isEmpty());
    QCOMPARE(outPath, tempPath);
    QVERIFY(outPath.endsWith(QStringLiteral(".png")) || outPath.endsWith(QStringLiteral(".jpg")));
    QVERIFY(QFileInfo(outPath).size() <= 1024LL * 1024LL);
    QVERIFY(QFile::remove(tempPath));
}

} // namespace

QTEST_MAIN(UserAvatarTest)
#include "useravatar-test.moc"
