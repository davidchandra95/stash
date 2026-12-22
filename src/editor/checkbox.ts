export type CheckboxState = {
  checked: boolean
  doing?: boolean
}

export function nextCheckboxState(
  current: CheckboxState,
  shiftKey: boolean,
): { checked: boolean; doing: boolean } {
  if (shiftKey) {
    return current.doing ? { checked: false, doing: false } : { checked: false, doing: true }
  }
  return current.checked ? { checked: false, doing: false } : { checked: true, doing: false }
}

export function checkboxAriaChecked(state: CheckboxState): 'true' | 'false' | 'mixed' {
  if (state.checked) return 'true'
  return state.doing ? 'mixed' : 'false'
}

export function checkboxMarkdownMark(state: CheckboxState): 'x' | '/' | ' ' {
  if (state.checked) return 'x'
  return state.doing ? '/' : ' '
}

const glyphTemplates = new WeakMap<Document, HTMLSpanElement>()

/** Shared, font-independent checkbox artwork for task items and inline checks. */
export function checkboxGlyph(doc: Document = document) {
  let template = glyphTemplates.get(doc)
  if (!template) {
    template = doc.createElement('span')
    template.className = 'checkbox-glyph'
    template.setAttribute('aria-hidden', 'true')
    const box = doc.createElement('span')
    box.className = 'checkbox-box'
    box.setAttribute('aria-hidden', 'true')
    const svg = doc.createElementNS('http://www.w3.org/2000/svg', 'svg')
    svg.setAttribute('viewBox', '0 0 16 16')
    const path = doc.createElementNS(svg.namespaceURI, 'path')
    path.setAttribute('d', 'M3.5 8.2 6.5 11 12.5 5')
    svg.append(path)
    box.append(svg)
    const spinner = doc.createElement('span')
    spinner.className = 'checkbox-spinner'
    spinner.setAttribute('aria-hidden', 'true')
    const spinnerSvg = doc.createElementNS('http://www.w3.org/2000/svg', 'svg')
    spinnerSvg.setAttribute('viewBox', '0 0 24 24')
    const loaderPaths = [
      'M12 2v4',
      'm16.2 7.8 2.9-2.9',
      'M18 12h4',
      'm16.2 16.2 2.9 2.9',
      'M12 18v4',
      'm4.9 19.1 2.9-2.9',
      'M2 12h4',
      'm4.9 4.9 2.9 2.9',
    ]
    for (const d of loaderPaths) {
      const ray = doc.createElementNS(spinnerSvg.namespaceURI, 'path')
      ray.setAttribute('d', d)
      spinnerSvg.append(ray)
    }
    spinner.append(spinnerSvg)
    template.append(box, spinner)
    glyphTemplates.set(doc, template)
  }
  return template.cloneNode(true) as HTMLSpanElement
}
