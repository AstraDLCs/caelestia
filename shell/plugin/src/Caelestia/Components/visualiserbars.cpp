#include "visualiserbars.hpp"

#include <qsggeometry.h>
#include <qsgnode.h>
#include <qsgvertexcolormaterial.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <numbers>

namespace caelestia::components {

namespace {

constexpr int kCornerSegments = 5;
constexpr double kHalfPi = std::numbers::pi * 0.5;
constexpr double kMaxBarHeightRatio = 0.4;
constexpr double kSettleEpsilon = 0.001;

struct BarStyle {
    qreal width = 0.0;
    qreal height = 0.0;
    qreal sideWidth = 0.4;
    qreal spacing = 0.0;
    qreal rounding = 0.0;
    QColor primary;
    QColor secondary;
};

QSGGeometry::ColoredPoint2D makeVertex(qreal x, qreal y, const QColor& primary, const QColor& secondary, qreal h) {
    const qreal maxBarHeight = h * kMaxBarHeightRatio;
    const auto t =
        static_cast<float>(maxBarHeight > 0.0 ? std::clamp((y - (h - maxBarHeight)) / maxBarHeight, 0.0, 1.0) : 1.0);

    const float r = primary.redF() + (secondary.redF() - primary.redF()) * t;
    const float g = primary.greenF() + (secondary.greenF() - primary.greenF()) * t;
    const float b = primary.blueF() + (secondary.blueF() - primary.blueF()) * t;
    const float a = primary.alphaF() + (secondary.alphaF() - primary.alphaF()) * t;

    // QSGVertexColorMaterial expects premultiplied RGBA bytes.
    QSGGeometry::ColoredPoint2D pt = {};
    pt.set(static_cast<float>(x), static_cast<float>(y), static_cast<unsigned char>(std::lround(r * a * 255.0F)),
        static_cast<unsigned char>(std::lround(g * a * 255.0F)),
        static_cast<unsigned char>(std::lround(b * a * 255.0F)), static_cast<unsigned char>(std::lround(a * 255.0F)));
    return pt;
}

void appendQuad(QVector<QSGGeometry::ColoredPoint2D>& verts, QVector<quint32>& indices, qreal x0, qreal y0, qreal x1,
    qreal y1, const BarStyle& style) {
    if (x1 <= x0 || y1 <= y0)
        return;

    const auto base = static_cast<quint32>(verts.size());
    verts.append(makeVertex(x0, y0, style.primary, style.secondary, style.height));
    verts.append(makeVertex(x1, y0, style.primary, style.secondary, style.height));
    verts.append(makeVertex(x0, y1, style.primary, style.secondary, style.height));
    verts.append(makeVertex(x1, y1, style.primary, style.secondary, style.height));

    indices.append(base);
    indices.append(base + 1U);
    indices.append(base + 2U);
    indices.append(base + 2U);
    indices.append(base + 1U);
    indices.append(base + 3U);
}

void appendCornerFan(QVector<QSGGeometry::ColoredPoint2D>& verts, QVector<quint32>& indices, qreal cx, qreal cy,
    qreal radius, double startAngle, double endAngle, const BarStyle& style) {
    const auto centerIdx = static_cast<quint32>(verts.size());
    verts.append(makeVertex(cx, cy, style.primary, style.secondary, style.height));

    for (int s = 0; s <= kCornerSegments; ++s) {
        const double frac = static_cast<double>(s) / static_cast<double>(kCornerSegments);
        const double angle = startAngle + (endAngle - startAngle) * frac;
        const qreal px = cx + std::cos(angle) * radius;
        const qreal py = cy + std::sin(angle) * radius;
        verts.append(makeVertex(px, py, style.primary, style.secondary, style.height));
    }

    for (int s = 0; s < kCornerSegments; ++s) {
        indices.append(centerIdx);
        indices.append(centerIdx + static_cast<quint32>(s + 1));
        indices.append(centerIdx + static_cast<quint32>(s + 2));
    }
}

void appendBar(QVector<QSGGeometry::ColoredPoint2D>& verts, QVector<quint32>& indices, qreal x, qreal barWidth,
    qreal barHeight, const BarStyle& style) {
    const qreal h = style.height;
    const qreal y = h - barHeight;
    const qreal r = (std::min)({ style.rounding, barWidth * 0.5, barHeight });

    if (r <= 0.5) {
        appendQuad(verts, indices, x, y, x + barWidth, h, style);
        return;
    }

    appendQuad(verts, indices, x, y + r, x + barWidth, h, style);
    if (barWidth > 2.0 * r)
        appendQuad(verts, indices, x + r, y, x + barWidth - r, y + r, style);

    appendCornerFan(verts, indices, x + r, y + r, r, std::numbers::pi, std::numbers::pi + kHalfPi, style);
    appendCornerFan(verts, indices, x + barWidth - r, y + r, r, -kHalfPi, 0.0, style);
}

void appendSide(QVector<QSGGeometry::ColoredPoint2D>& verts, QVector<quint32>& indices,
    const QVector<double>& displayValues, const BarStyle& style, bool rightSide) {
    const auto count = displayValues.size();
    if (count == 0)
        return;

    const qreal sideW = style.width * style.sideWidth;
    const qreal slotWidth = sideW / static_cast<qreal>(count);
    const qreal barWidth = slotWidth - style.spacing;
    if (barWidth <= 0.0)
        return;

    const qreal sideOffset = rightSide ? style.width * (1.0 - style.sideWidth) : 0.0;
    const qreal maxBarHeight = style.height * kMaxBarHeightRatio;

    for (qsizetype i = 0; i < count; ++i) {
        const qsizetype valueIndex = rightSide ? i : (count - i - 1);
        const qreal value = std::clamp(displayValues[valueIndex], 0.0, 1.0);
        const qreal barHeight = value * maxBarHeight;
        if (barHeight <= 0.0)
            continue;

        const qreal x = static_cast<qreal>(i) * slotWidth + sideOffset;
        appendBar(verts, indices, x, barWidth, barHeight, style);
    }
}

} // namespace

VisualiserBars::VisualiserBars(QQuickItem* parent)
    : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void VisualiserBars::geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size()) {
        m_geometryDirty = true;
        update();
    }
}

QSGNode* VisualiserBars::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData* data) {
    Q_UNUSED(data);

    const qreal w = width();
    const qreal h = height();
    if (m_displayValues.isEmpty() || w <= 0.0 || h <= 0.0) {
        delete oldNode;
        m_geometryDirty = true;
        return nullptr;
    }

    auto* node = static_cast<QSGGeometryNode*>(oldNode);
    if (!node) {
        node = new QSGGeometryNode();
        auto* geom =
            new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0, 0, QSGGeometry::UnsignedIntType);
        geom->setDrawingMode(QSGGeometry::DrawTriangles);
        node->setGeometry(geom);
        node->setFlag(QSGNode::OwnsGeometry);

        auto* mat = new QSGVertexColorMaterial();
        mat->setFlag(QSGMaterial::Blending, true);
        node->setMaterial(mat);
        node->setFlag(QSGNode::OwnsMaterial);
        m_geometryDirty = true;
    }

    if (!m_geometryDirty)
        return node;

    const BarStyle style = {
        .width = w,
        .height = h,
        .sideWidth = m_sideWidth,
        .spacing = m_spacing,
        .rounding = m_rounding,
        .primary = m_primaryColor,
        .secondary = m_secondaryColor,
    };

    const auto estimatedBars = m_displayValues.size() * 2;
    m_verts.clear();
    m_indices.clear();
    if (m_verts.capacity() < estimatedBars * 20)
        m_verts.reserve(estimatedBars * 20);
    if (m_indices.capacity() < estimatedBars * 42)
        m_indices.reserve(estimatedBars * 42);

    appendSide(m_verts, m_indices, m_displayValues, style, false);
    appendSide(m_verts, m_indices, m_displayValues, style, true);

    QSGGeometry* const geom = node->geometry();
    geom->allocate(static_cast<int>(m_verts.size()), static_cast<int>(m_indices.size()));
    if (!m_verts.isEmpty())
        std::memcpy(geom->vertexData(), m_verts.constData(),
            static_cast<size_t>(m_verts.size()) * sizeof(QSGGeometry::ColoredPoint2D));
    if (!m_indices.isEmpty())
        std::memcpy(geom->indexData(), m_indices.constData(), static_cast<size_t>(m_indices.size()) * sizeof(quint32));

    node->markDirty(QSGNode::DirtyGeometry);
    m_geometryDirty = false;
    return node;
}

void VisualiserBars::advance(qreal dt) {
    if (m_displayValues.isEmpty() || m_settled)
        return;

    if (m_animationDuration <= 0) {
        m_displayValues = m_targetValues;
        m_geometryDirty = true;
        update();
        m_settled = true;
        emit settledChanged();
        return;
    }

    const qreal dtMs = dt * 1000.0;
    const qreal tau = static_cast<qreal>(m_animationDuration) / 3.0;
    const qreal alpha = 1.0 - std::exp(-dtMs / tau);

    bool allSettled = true;
    for (qsizetype i = 0; i < m_displayValues.size(); ++i) {
        const double diff = m_targetValues[i] - m_displayValues[i];
        if (std::abs(diff) > kSettleEpsilon) {
            m_displayValues[i] += diff * alpha;
            allSettled = false;
        } else {
            m_displayValues[i] = m_targetValues[i];
        }
    }

    m_geometryDirty = true;
    update();

    if (allSettled && !m_settled) {
        m_settled = true;
        emit settledChanged();
    }
}

QVector<double> VisualiserBars::values() const {
    return m_targetValues;
}

void VisualiserBars::setValues(const QVector<double>& values) {
    m_targetValues = values;

    if (m_displayValues.size() != values.size()) {
        m_displayValues.resize(values.size(), 0.0);
        m_geometryDirty = true;
    }

    if (values.isEmpty()) {
        m_geometryDirty = true;
        update();
        if (!m_settled) {
            m_settled = true;
            emit settledChanged();
        }
    } else if (m_settled) {
        m_settled = false;
        emit settledChanged();
    }

    emit valuesChanged();
}

bool VisualiserBars::settled() const {
    return m_settled;
}

QColor VisualiserBars::primaryColor() const {
    return m_primaryColor;
}

void VisualiserBars::setPrimaryColor(const QColor& color) {
    if (m_primaryColor == color)
        return;
    m_primaryColor = color;
    m_geometryDirty = true;
    emit primaryColorChanged();
    update();
}

QColor VisualiserBars::secondaryColor() const {
    return m_secondaryColor;
}

void VisualiserBars::setSecondaryColor(const QColor& color) {
    if (m_secondaryColor == color)
        return;
    m_secondaryColor = color;
    m_geometryDirty = true;
    emit secondaryColorChanged();
    update();
}

qreal VisualiserBars::rounding() const {
    return m_rounding;
}

void VisualiserBars::setRounding(qreal rounding) {
    if (qFuzzyCompare(m_rounding, rounding))
        return;
    m_rounding = rounding;
    m_geometryDirty = true;
    emit roundingChanged();
    update();
}

qreal VisualiserBars::spacing() const {
    return m_spacing;
}

void VisualiserBars::setSpacing(qreal spacing) {
    if (qFuzzyCompare(m_spacing, spacing))
        return;
    m_spacing = spacing;
    m_geometryDirty = true;
    emit spacingChanged();
    update();
}

qreal VisualiserBars::sideWidth() const {
    return m_sideWidth;
}

void VisualiserBars::setSideWidth(qreal sideWidth) {
    if (qFuzzyCompare(m_sideWidth, sideWidth))
        return;
    m_sideWidth = sideWidth;
    m_geometryDirty = true;
    emit sideWidthChanged();
    update();
}

int VisualiserBars::animationDuration() const {
    return m_animationDuration;
}

void VisualiserBars::setAnimationDuration(int duration) {
    if (m_animationDuration == duration)
        return;
    m_animationDuration = duration;
    emit animationDurationChanged();
}

} // namespace caelestia::components
