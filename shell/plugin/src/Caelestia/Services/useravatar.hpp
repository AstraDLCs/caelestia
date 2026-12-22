// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>

class QFileSystemWatcher;
class QTimer;

namespace caelestia::services {

class UserAvatar : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_DISABLE_COPY_MOVE(UserAvatar)
    Q_MOC_INCLUDE(<qfilesystemwatcher.h>)
    Q_MOC_INCLUDE(<qtimer.h>)

    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    explicit UserAvatar(QObject* parent = nullptr);
    explicit UserAvatar(const QString& faceFile, QObject* parent);
    ~UserAvatar() override;

    [[nodiscard]] QString path() const;
    [[nodiscard]] int revision() const;

    Q_INVOKABLE int setAvatar(const QString& source);

    [[nodiscard]] static bool writeFaceFile(
        const QString& sourcePath, const QString& faceFile, bool allowReplaceSymlink);

signals:
    void pathChanged();
    void revisionChanged();
    void avatarUpdateFinished(int requestId, bool success, const QString& sourcePath);

private slots:
    void onAccountsChanged();

private:
    void fetchIconFileAsync(bool allowBump);
    void onWatchedFileChanged(const QString& changedPath);
    void onWatchedDirChanged();
    void refreshState();
    void syncWatches();
    void finishSetAvatar(int requestId, bool ok, const QString& source);

    QString m_userObjectPath;
    QString m_faceFile;
    QString m_accountsIconFile;
    QString m_path;
    int m_revision = 0;
    int m_nextRequestId = 0;
    bool m_activePathTouched = false;
    bool m_setInFlight = false;
    QFileSystemWatcher* m_watcher = nullptr;
    QTimer* m_refreshTimer = nullptr;
};

} // namespace caelestia::services
