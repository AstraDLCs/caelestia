#include "cachingimageprovider.hpp"

#include <qfileinfo.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qloggingcategory.h>
#include <qmutex.h>
#include <qthreadpool.h>

#include <memory>

#include "imagecacher.hpp"

Q_LOGGING_CATEGORY(lcCProv, "caelestia.images.cacheprovider", QtInfoMsg)

namespace caelestia::images {

namespace {

QImage atRequestedSize(QImage image, const QSize& requestedSize) {
    if (image.isNull() || requestedSize.isEmpty() || image.size() == requestedSize)
        return image;

    return image.scaled(requestedSize, Qt::IgnoreAspectRatio, Qt::FastTransformation);
}

struct LoadResult {
    QImage image;
    QString error;
};

QString resolvePath(const QString& id) {
    QString path = QString::fromUtf8(id.toUtf8().percentDecoded());
    if (!path.startsWith(QLatin1Char('/')))
        path.prepend(QLatin1Char('/'));
    return path;
}

LoadResult loadWholeImage(const QString& path) {
    LoadResult result;
    result.image = QImage(path);
    if (result.image.isNull()) {
        result.error = QStringLiteral("Failed to decode source: ") + path;
        qCWarning(lcCProv).noquote() << result.error;
    }
    return result;
}

// Completes the extent the request left at zero from the source's aspect ratio. Returns false,
// with result.error set, when the source size cannot be read.
bool fillMissingExtent(QSize& size, const QString& path, LoadResult& result) {
    const QImageReader sourceReader(path);
    const QSize sourceSize = sourceReader.size();
    if (!sourceSize.isValid() || sourceSize.isEmpty()) {
        result.error = QStringLiteral("Could not determine source size for: ") + path;
        qCWarning(lcCProv).noquote() << result.error;
        return false;
    }

    if (size.width() <= 0)
        size.setWidth(qRound(size.height() * sourceSize.width() / static_cast<qreal>(sourceSize.height())));
    else
        size.setHeight(qRound(size.width() * sourceSize.height() / static_cast<qreal>(sourceSize.width())));
    return true;
}

QImage readCached(const QString& cachePath, const QSize& size) {
    QImageReader reader(cachePath);
    if (!reader.canRead())
        return {};

    // Not const: a const local cannot be moved out of on return
    QImage image = atRequestedSize(reader.read(), size);
    if (image.isNull())
        return {};

    ImageCacher::noteAccess(cachePath);
    return image;
}

QImage decodeCold(const QString& path, const QSize& size, ImageCacher::FillMode fillMode) {
    QImageReader reader(path);
    reader.setAutoTransform(true);
    if (fillMode == ImageCacher::FillMode::Stretch) {
        reader.setScaledSize(size);
        return reader.read();
    }

    const QSize source = reader.size();
    if (source.isValid() && !source.isEmpty()) {
        const Qt::AspectRatioMode mode =
            fillMode == ImageCacher::FillMode::Crop ? Qt::KeepAspectRatioByExpanding : Qt::KeepAspectRatio;
        reader.setScaledSize(source.scaled(size, mode));
    }
    return reader.read();
}

// Qt owns the response and deletes it as soon as the requesting Image goes away or
// changes source, which can happen while this is still running.
LoadResult loadImage(const QString& id, const QSize& requestedSize, ImageCacher::FillMode fillMode) {
    const QString path = resolvePath(id);
    if (!QFileInfo::exists(path)) {
        LoadResult missing;
        missing.error = QStringLiteral("Source file does not exist: ") + path;
        qCWarning(lcCProv).noquote() << missing.error;
        return missing;
    }

    QSize size = requestedSize;
    const bool needsW = size.width() <= 0;
    const bool needsH = size.height() <= 0;

    if (needsW && needsH) {
        qCDebug(lcCProv).noquote() << "Given source size is invalid, returning original:" << path;
        return loadWholeImage(path);
    }

    LoadResult result;
    if ((needsW || needsH) && !fillMissingExtent(size, path, result))
        return result;

    const auto cachePath = ImageCacher::cachePathFor(path, size, fillMode);
    if (!cachePath.isEmpty()) {
        result.image = readCached(cachePath, size);
        if (!result.image.isNull())
            return result;

        ImageCacher::runJob(path, cachePath, size, fillMode);

        result.image = readCached(cachePath, size);
        if (!result.image.isNull())
            return result;
    }

    result.image = decodeCold(path, size, fillMode);
    if (result.image.isNull())
        result.image = QImage(path);
    if (result.image.isNull()) {
        result.error = QStringLiteral("Failed to decode source: ") + path;
        qCWarning(lcCProv).noquote() << result.error;
    }
    return result;
}

class CachingImageResponse;

struct ResponseLink {
    QMutex mutex;
    CachingImageResponse* response = nullptr;
};

class CachingImageResponse final : public QQuickImageResponse {
public:
    CachingImageResponse(const QString& id, const QSize& requestedSize, ImageCacher::FillMode fillMode)
        : m_link(std::make_shared<ResponseLink>()) {
        m_link->response = this;

        QThreadPool::globalInstance()->start([link = m_link, id, requestedSize, fillMode] {
            const LoadResult result = loadImage(id, requestedSize, fillMode);

            const QMutexLocker locker(&link->mutex);
            if (!link->response)
                return;

            // Queued, so finished() is emitted on the response's own thread, after
            // requestImageResponse() has returned and Qt has connected to it. The
            // response is the context object, so the call is dropped if it is deleted
            // before the event is delivered.
            CachingImageResponse* const response = link->response;
            QMetaObject::invokeMethod(
                response,
                [response, result] {
                    response->deliver(result);
                },
                Qt::QueuedConnection);
        });
    }

    ~CachingImageResponse() override {
        const QMutexLocker locker(&m_link->mutex);
        m_link->response = nullptr;
    }

    [[nodiscard]] QQuickTextureFactory* textureFactory() const override {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    [[nodiscard]] QString errorString() const override { return m_error; }

private:
    void deliver(const LoadResult& result) {
        m_image = result.image;
        m_error = result.error;
        emit finished();
    }

    std::shared_ptr<ResponseLink> m_link;
    QImage m_image;
    QString m_error;
};

} // namespace

CachingImageProvider::CachingImageProvider(FillMode fillMode)
    : m_fillMode(fillMode) {}

QQuickImageResponse* CachingImageProvider::requestImageResponse(const QString& id, const QSize& requestedSize) {
    return new CachingImageResponse(id, requestedSize, m_fillMode);
}

} // namespace caelestia::images
