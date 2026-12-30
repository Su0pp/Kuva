// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QImage>
#include <QPointF>
#include <QVariantList>

// Markup made in edit mode, as a list of maps in the rotated (uncropped) image's pixels:
//   pen      color, width, points [x0, y0, x1, y1, …]
//   highlighter   the same, drawn see-through with flat ends
//   line / arrow   color, width, x1, y1, x2, y2
//   box / ellipse  color, width, x, y, w, h, fill ("soft", "solid" or "" for an outline)
//   spotlight      x, y, w, h, round (an ellipse), dim (0 to 1): everything outside every
//                  spotlight is darkened by the strongest `dim`, under all other marks
//   text     color, size, x, y (top left), text
//   step     color, size (diameter), x, y (centre); numbered 1, 2, 3… in list order
//   blur / pixelate   x, y, w, h, block (pixels per block)
// The viewer draws the same things in qml/MarkupOverlay.qml (all but the last line) and
// qml/Viewer.qml (blur, pixelate); keep the drawing in step.
namespace Markup {

// Blurs and pixelates in place. Runs before the crop and the colour adjustments.
void redact(QImage &img, const QVariantList &marks);
// Draws everything else on top; `offset` is the crop's top left.
// Runs after the crop and the colour adjustments, so markup keeps its colours.
void annotate(QImage &img, const QVariantList &marks, const QPointF &offset);

// Brush strokes on a picture without its background: { type "keep" or "erase", width,
// points }, in the picture's own pixels, before any turning. "keep" brings back what
// `original` has there. The same in shaders/cutbrush.frag.
void brush(QImage &cutout, const QImage &original, const QVariantList &strokes);

bool hasAnnotations(const QVariantList &marks);

} // namespace Markup
