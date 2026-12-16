#include <QtCore>
#include <QtGui>
#include <QtQml>
#include <QtQuick>
#include <QtTest>

#include "cursorthemebridge.hpp"

namespace caelestia::services {

class CursorThemeTest : public QObject {
    Q_OBJECT

private slots:

    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void constructorIsLazyAndDoesNotScanThemes() {
        QTemporaryDir configDir;
        QVERIFY(configDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());

        QTemporaryDir iconsDir;
        QVERIFY(iconsDir.isValid());
        QDir(iconsDir.path()).mkpath(QStringLiteral("test_theme/cursors"));
        qputenv("XCURSOR_PATH", iconsDir.path().toUtf8());

        CursorThemeBridge bridge;
        QVERIFY(bridge.themes().isEmpty());
    }

    void hiddenThemesAreExcludedAndValidThemesAreListed() {
        QTemporaryDir iconsDir;
        QVERIFY(iconsDir.isValid());
        const QString base = iconsDir.path();
        QDir root(base);

        QVERIFY(root.mkpath(QStringLiteral("hidden_theme/cursors")));
        {
            QFile f(base + QStringLiteral("/hidden_theme/index.theme"));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("[Icon Theme]\nName=Hidden Cursor\nHidden=true\n");
        }

        QVERIFY(root.mkpath(QStringLiteral("visible_theme/cursors_scalable/left_ptr")));
        {
            QFile f(base + QStringLiteral("/visible_theme/index.theme"));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("[Icon Theme]\nName=Visible Cursor\n");
        }
        {
            QFile svg(base + QStringLiteral("/visible_theme/cursors_scalable/left_ptr/left_ptr.svg"));
            QVERIFY(svg.open(QIODevice::WriteOnly));
            svg.write("<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32'>"
                      "<rect x='4' y='4' width='20' height='20' fill='black'/></svg>");
        }

        qputenv("XCURSOR_PATH", base.toUtf8());

        QQmlEngine engine;
        std::unique_ptr<CursorThemeBridge> bridge(CursorThemeBridge::create(&engine, nullptr));
        bridge->refresh();

        const QVariantList themes = bridge->themes();
        QStringList values;
        QVariantMap visibleEntry;
        for (const QVariant& item : themes) {
            const QVariantMap map = item.toMap();
            const QString value = map.value(QStringLiteral("value")).toString();
            values.append(value);
            if (value == QStringLiteral("visible_theme"))
                visibleEntry = map;
        }

        QVERIFY(!values.contains(QStringLiteral("hidden_theme")));
        QVERIFY(values.contains(QStringLiteral("visible_theme")));
        QCOMPARE(visibleEntry.value(QStringLiteral("label")).toString(), QStringLiteral("Visible Cursor"));
        QCOMPARE(visibleEntry.value(QStringLiteral("preview")).toString(),
            QStringLiteral("image://cursor-preview/visible_theme"));

        auto* provider = dynamic_cast<QQuickImageProvider*>(engine.imageProvider(QStringLiteral("cursor-preview")));
        QVERIFY(provider != nullptr);

        QSize actualSize;
        const QImage preview = provider->requestImage(QStringLiteral("visible_theme"), &actualSize, QSize(20, 20));
        QVERIFY(!preview.isNull());
        QCOMPARE(preview.size(), actualSize);

        const QImage missing = provider->requestImage(QStringLiteral("hidden_theme"), &actualSize, QSize(20, 20));
        QVERIFY(missing.isNull());
    }

    void applyValidatesThemeAndClampsSize() {
        QTemporaryDir configDir;
        QVERIFY(configDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());

        QTemporaryDir iconsDir;
        QVERIFY(iconsDir.isValid());
        QDir(iconsDir.path()).mkpath(QStringLiteral("custom_cursor/cursors"));
        qputenv("XCURSOR_PATH", iconsDir.path().toUtf8());

        CursorThemeBridge bridge;
        QVERIFY(!bridge.apply(QString(), 24));
        QVERIFY(!bridge.apply(QStringLiteral("nonexistent_cursor"), 24));
        QVERIFY(bridge.apply(QStringLiteral("custom_cursor"), 200));
        QCOMPARE(bridge.currentTheme(), QStringLiteral("custom_cursor"));
        QCOMPARE(bridge.currentSize(), 128);

        // No-op reapply should still succeed without altering state.
        QVERIFY(bridge.apply(QStringLiteral("custom_cursor"), 128));
    }
};

} // namespace caelestia::services

QTEST_MAIN(caelestia::services::CursorThemeTest)

#include "cursortheme-test.moc"
