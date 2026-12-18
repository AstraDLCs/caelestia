#pragma once

#include <qobject.h>
#include <qprocess.h>
#include <qstring.h>
#include <qstringlist.h>

namespace caelestia::services {

class ManagedProcess : public QObject {
    Q_OBJECT

public:
    ManagedProcess(QString program, QStringList args, QObject* parent = nullptr);
    ~ManagedProcess() override;

    void start();
    void stop();
    [[nodiscard]] bool isRunning() const;

signals:
    void line(const QByteArray& line);
    void exited(bool cleanExit, int exitCode);
    void failedToStart();

private:
    QString m_program;
    QStringList m_args;
    QProcess* m_process = nullptr;
};

} // namespace caelestia::services
