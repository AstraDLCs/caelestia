// SPDX-License-Identifier: GPL-3.0-only
#include <qfile.h>
#include <qfileinfo.h>
#include <qsignalspy.h>
#include <qtemporarydir.h>
#include <qtest.h>

#include "useravatar.hpp"

using caelestia::services::UserAvatar;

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

    QVERIFY(UserAvatar::writeFaceFile(src, link, false));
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

    QVERIFY(UserAvatar::writeFaceFile(src, link, true));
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
    QVERIFY(UserAvatar::writeFaceFile(src, dst, false));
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
    QVERIFY(UserAvatar::writeFaceFile(same, same, true));
    QCOMPARE(readBytes(same), QByteArray("KEEP"));

    const QString missing = dir.filePath(QStringLiteral("missing.png"));
    QVERIFY(!UserAvatar::writeFaceFile(missing, same, true));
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
    QVERIFY(UserAvatar::writeFaceFile(staged, facePath, true));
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

} // namespace

QTEST_MAIN(UserAvatarTest)
#include "useravatar-test.moc"
