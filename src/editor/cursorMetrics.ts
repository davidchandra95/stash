// A DOM text rectangle includes the font's internal leading. Its center need
// not match the visible letters (particularly with Sofia Pro).
type MetricsEntry = {
  baseline: number
  capHeight: number
  textHeight: number
  lineBaseline: number
}

const maxCachedFonts = 64

export class CursorMetrics {
  private cache = new Map<string, MetricsEntry | null>()
  private canvas: HTMLCanvasElement | null = null

  clear() {
    this.cache.clear()
  }

  offset(source: Element, height: number): number {
    const document = source.ownerDocument
    const style = document.defaultView!.getComputedStyle(source)
    if (!(parseFloat(style.fontSize) > 0)) return 0
    const font = `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
    const key = `${font}|${style.lineHeight}|${style.fontFeatureSettings}|${style.fontVariationSettings}`
    let metrics = this.cache.get(key)
    if (metrics === undefined) {
      if (!this.canvas || this.canvas.ownerDocument !== document)
        this.canvas = document.createElement('canvas')
      const context = this.canvas.getContext('2d')
      if (!context) return 0
      context.font = font
      // H is constant across typing and has neither accents nor descenders.
      // Preserve the existing caret height, centering it on the capital body.
      const capHeight = context.measureText('H').actualBoundingBoxAscent
      if (!(capHeight > 0)) {
        metrics = null
      } else {
        const probe = document.createElement('div')
        probe.style.cssText =
          'position:fixed;left:0;top:0;visibility:hidden;pointer-events:none;white-space:pre;padding:0;border:0;margin:0;'
        probe.style.font = font
        probe.style.lineHeight = style.lineHeight
        probe.style.fontFeatureSettings = style.fontFeatureSettings
        probe.style.fontVariationSettings = style.fontVariationSettings
        const text = document.createTextNode('H')
        const baseline = document.createElement('span')
        baseline.style.cssText =
          'display:inline-block;width:0;height:0;padding:0;margin:0;border:0;vertical-align:baseline;'
        probe.append(text, baseline)
        document.body.append(probe)
        try {
          const range = document.createRange()
          range.selectNodeContents(text)
          const rect = range.getBoundingClientRect()
          const y = baseline.getBoundingClientRect().top
          metrics =
            rect.height > 0
              ? {
                  baseline: y - rect.top,
                  capHeight,
                  textHeight: rect.height,
                  lineBaseline: y - probe.getBoundingClientRect().top,
                }
              : null
        } finally {
          probe.remove()
        }
      }
      if (this.cache.size >= maxCachedFonts) {
        const oldest = this.cache.keys().next().value
        if (oldest !== undefined) this.cache.delete(oldest)
      }
      this.cache.set(key, metrics)
    }
    if (!metrics) return 0
    // Empty paragraphs can expose the full line box rather than a text rect.
    const baseline =
      Math.abs(height - metrics.textHeight) < 1 ? metrics.baseline : metrics.lineBaseline
    const offset = baseline - metrics.capHeight / 2 - height / 2
    return Number.isFinite(offset) ? offset : 0
  }
}
