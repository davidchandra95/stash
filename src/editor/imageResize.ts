import { getRenderedAttributes, mergeAttributes, type Editor } from '@tiptap/core'
import type { Node as ProseMirrorNode } from '@tiptap/pm/model'
import type { NodeView } from '@tiptap/pm/view'
import { holdResizeCursor } from '../dragCursor'

export type ImageResizeHandle = 'top-left' | 'top-right' | 'bottom-left' | 'bottom-right'

export interface ImageResizeBounds {
  startWidth: number
  startHeight: number
  aspectRatio: number
  minWidth: number
  minHeight: number
  maxWidth: number
  maxHeight: number
}

const handles: ImageResizeHandle[] = ['top-left', 'top-right', 'bottom-left', 'bottom-right']
const managedAttributes = new Set(['src', 'width', 'height'])

function positiveFinite(value: number): number | null {
  return Number.isFinite(value) && value > 0 ? value : null
}

function parsePixelLimit(value: string): number {
  if (!value || value === 'none') return Infinity
  if (!value.endsWith('px')) return Infinity
  const parsed = Number.parseFloat(value)
  return Number.isFinite(parsed) && parsed > 0 ? parsed : Infinity
}

/**
 * Computes new image dimensions while strictly preserving aspect ratio.
 * Clamps symmetrically whenever either width or height hits a minimum or maximum bound.
 */
export function computeSymmetricImageSize(
  handle: ImageResizeHandle,
  deltaX: number,
  deltaY: number,
  bounds: ImageResizeBounds,
): { width: number; height: number } {
  const startWidth = positiveFinite(bounds.startWidth) ?? Math.max(1, bounds.minWidth)
  const startHeight = positiveFinite(bounds.startHeight) ?? Math.max(1, bounds.minHeight)
  const ratio = positiveFinite(bounds.aspectRatio) ?? startWidth / startHeight

  const isRight = handle.includes('right')
  const isBottom = handle.includes('bottom')
  const rawWidth = startWidth + (isRight ? deltaX : -deltaX)
  const rawHeight = startHeight + (isBottom ? deltaY : -deltaY)

  const relX = Math.abs((rawWidth - startWidth) / startWidth)
  const relY = Math.abs((rawHeight - startHeight) / startHeight)
  const desiredWidth = relX >= relY ? rawWidth : rawHeight * ratio

  const maxW = positiveFinite(bounds.maxWidth) ?? Infinity
  const maxH = positiveFinite(bounds.maxHeight) ?? Infinity
  const effectiveMaxWidth = Math.min(maxW, maxH * ratio)

  const minW = Math.max(1, bounds.minWidth)
  const minH = Math.max(1, bounds.minHeight)
  const effectiveMinWidth = Math.min(effectiveMaxWidth, Math.max(minW, minH * ratio))

  const clampedWidth = Math.min(effectiveMaxWidth, Math.max(effectiveMinWidth, desiredWidth))

  const maxRoundedWidth = Number.isFinite(effectiveMaxWidth)
    ? Math.max(1, Math.floor(effectiveMaxWidth))
    : Infinity
  const width = Math.min(maxRoundedWidth, Math.max(1, Math.round(clampedWidth)))

  const maxRoundedHeight = Number.isFinite(maxH) ? Math.max(1, Math.floor(maxH)) : Infinity
  const height = Math.min(maxRoundedHeight, Math.max(1, Math.round(width / ratio)))

  return { width, height }
}

/** Measures the available content-box width and any explicit CSS pixel max bounds for an image. */
export function measureMaxImageSize(
  container: HTMLElement,
  img: HTMLImageElement,
  editorDom: HTMLElement,
): { maxWidth: number; maxHeight: number } {
  let host: HTMLElement | null = container.parentElement
  while (host && host !== editorDom) {
    const display = getComputedStyle(host).display
    if (display && display !== 'inline' && display !== 'contents') break
    host = host.parentElement
  }
  const target = host ?? editorDom
  const targetStyle = getComputedStyle(target)
  const paddingX =
    (Number.parseFloat(targetStyle.paddingLeft) || 0) +
    (Number.parseFloat(targetStyle.paddingRight) || 0)
  const availableWidth = target.clientWidth - paddingX

  const imgStyle = getComputedStyle(img)
  const cssMaxWidth = parsePixelLimit(imgStyle.maxWidth)
  const cssMaxHeight = parsePixelLimit(imgStyle.maxHeight)

  const maxWidth =
    availableWidth > 0 ? Math.min(availableWidth, cssMaxWidth) : cssMaxWidth
  return { maxWidth, maxHeight: cssMaxHeight }
}

function cursorForHandle(handle: ImageResizeHandle): 'nwse' | 'nesw' {
  return handle === 'top-left' || handle === 'bottom-right' ? 'nwse' : 'nesw'
}

function positionHandle(handleEl: HTMLElement, handle: ImageResizeHandle) {
  handleEl.style.position = 'absolute'
  if (handle.includes('top')) handleEl.style.top = '0'
  if (handle.includes('bottom')) handleEl.style.bottom = '0'
  if (handle.includes('left')) handleEl.style.left = '0'
  if (handle.includes('right')) handleEl.style.right = '0'
}

export interface SymmetricImageNodeViewOptions {
  node: ProseMirrorNode
  editor: Editor
  getPos: () => number | undefined
  HTMLAttributes: Record<string, unknown>
  extensionHTMLAttributes: Record<string, unknown>
  name: string
  minWidth: number
  minHeight: number
}

export function createSymmetricImageNodeView({
  node,
  editor,
  getPos,
  HTMLAttributes,
  extensionHTMLAttributes,
  name,
  minWidth,
  minHeight,
}: SymmetricImageNodeViewOptions): NodeView {
  let currentNode = node
  let previousHTMLAttributes: Record<string, unknown> = { ...HTMLAttributes }
  let isResizing = false
  let activeHandle: ImageResizeHandle | null = null
  let startX = 0
  let startY = 0
  let activeBounds: ImageResizeBounds | null = null
  let lastSize: { width: number; height: number } | null = null
  let releaseCursor: (() => void) | null = null
  let lastEditableState: boolean | undefined

  const img = document.createElement('img')
  img.draggable = false

  const merged = mergeAttributes(extensionHTMLAttributes, HTMLAttributes)
  Object.entries(merged).forEach(([key, value]) => {
    if (value != null && !managedAttributes.has(key)) img.setAttribute(key, String(value))
  })

  const syncImageSource = (src: unknown) => {
    if (typeof src === 'string' && src !== '') {
      if (img.getAttribute('src') !== src) img.src = src
      return
    }
    if (img.hasAttribute('src')) img.removeAttribute('src')
    if (img.src !== '') img.src = ''
  }

  const applyNodeSize = (targetNode: ProseMirrorNode) => {
    const width = Number(targetNode.attrs.width)
    img.style.width = Number.isFinite(width) && width > 0 ? `${width}px` : ''
    img.style.height = 'auto'
  }

  syncImageSource(merged.src ?? HTMLAttributes.src)
  applyNodeSize(currentNode)

  const wrapper = document.createElement('div')
  wrapper.style.position = 'relative'
  wrapper.style.display = 'block'
  wrapper.dataset.resizeWrapper = ''
  wrapper.appendChild(img)

  const container = document.createElement('div')
  container.dataset.resizeContainer = ''
  container.dataset.node = currentNode.type.name
  container.style.display = currentNode.type.isInline ? 'inline-flex' : 'flex'
  container.appendChild(wrapper)

  const showNodeView = () => {
    container.style.visibility = ''
    container.style.pointerEvents = ''
  }
  container.style.visibility = 'hidden'
  container.style.pointerEvents = 'none'
  if (img.complete && img.naturalWidth > 0) showNodeView()
  else {
    img.onload = showNodeView
    img.onerror = showNodeView
  }

  const updateResize = (clientX: number, clientY: number) => {
    if (!isResizing || !activeHandle || !activeBounds) return
    const next = computeSymmetricImageSize(
      activeHandle,
      clientX - startX,
      clientY - startY,
      activeBounds,
    )
    lastSize = next
    img.style.width = `${next.width}px`
    img.style.height = `${next.height}px`
  }

  const onMouseMove = (event: MouseEvent) => {
    updateResize(event.clientX, event.clientY)
  }

  const onTouchMove = (event: TouchEvent) => {
    const touch = event.touches[0]
    if (!touch) return
    event.preventDefault()
    updateResize(touch.clientX, touch.clientY)
  }

  const cleanupDrag = () => {
    isResizing = false
    activeHandle = null
    activeBounds = null
    container.dataset.resizeState = 'false'
    releaseCursor?.()
    releaseCursor = null
    document.removeEventListener('mousemove', onMouseMove)
    document.removeEventListener('mouseup', onMouseUp)
    document.removeEventListener('touchmove', onTouchMove)
    document.removeEventListener('touchend', onMouseUp)
    document.removeEventListener('touchcancel', onMouseUp)
    document.removeEventListener('keydown', onKeyDown)
    window.removeEventListener('blur', onMouseUp)
  }

  const cancelResize = () => {
    if (!isResizing) return
    lastSize = null
    cleanupDrag()
    applyNodeSize(currentNode)
  }

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key !== 'Escape') return
    event.preventDefault()
    cancelResize()
  }

  const onMouseUp = () => {
    if (!isResizing) return
    const committed = lastSize
    lastSize = null
    cleanupDrag()
    img.style.height = 'auto'
    if (!committed) return
    const pos = getPos()
    if (pos === undefined) return
    editor
      .chain()
      .setNodeSelection(pos)
      .updateAttributes(name, { width: committed.width, height: committed.height })
      .run()
  }

  const startResize = (event: MouseEvent | TouchEvent, handle: ImageResizeHandle) => {
    if (!editor.isEditable) return
    if ('button' in event && event.button !== 0) return
    event.preventDefault()
    event.stopPropagation()

    const point = 'touches' in event ? event.touches[0] : event
    if (!point) return

    const rect = img.getBoundingClientRect()
    const startWidth =
      positiveFinite(img.offsetWidth) ??
      positiveFinite(rect.width) ??
      positiveFinite(Number(currentNode.attrs.width)) ??
      minWidth
    const startHeight =
      positiveFinite(img.offsetHeight) ??
      positiveFinite(rect.height) ??
      positiveFinite(Number(currentNode.attrs.height)) ??
      minHeight
    const aspectRatio =
      img.naturalWidth > 0 && img.naturalHeight > 0
        ? img.naturalWidth / img.naturalHeight
        : startWidth / startHeight
    const { maxWidth, maxHeight } = measureMaxImageSize(container, img, editor.view.dom)

    isResizing = true
    activeHandle = handle
    startX = point.clientX
    startY = point.clientY
    lastSize = null
    activeBounds = {
      startWidth,
      startHeight,
      aspectRatio,
      minWidth,
      minHeight,
      maxWidth,
      maxHeight,
    }

    container.dataset.resizeState = 'true'
    releaseCursor?.()
    releaseCursor = holdResizeCursor(cursorForHandle(handle))

    document.addEventListener('mousemove', onMouseMove)
    document.addEventListener('mouseup', onMouseUp)
    document.addEventListener('touchmove', onTouchMove, { passive: false })
    document.addEventListener('touchend', onMouseUp)
    document.addEventListener('touchcancel', onMouseUp)
    document.addEventListener('keydown', onKeyDown)
    window.addEventListener('blur', onMouseUp)
  }

  const handleElements = new Map<ImageResizeHandle, HTMLElement>()

  const attachHandles = () => {
    handles.forEach((handle) => {
      const el = document.createElement('div')
      el.dataset.resizeHandle = handle
      positionHandle(el, handle)
      el.addEventListener('mousedown', (event) => startResize(event, handle))
      el.addEventListener('touchstart', (event) => startResize(event, handle), { passive: false })
      handleElements.set(handle, el)
      wrapper.appendChild(el)
    })
  }

  const removeHandles = () => {
    handleElements.forEach((el) => el.remove())
    handleElements.clear()
  }

  const onEditorUpdate = () => {
    const isEditable = editor.isEditable
    if (isEditable === lastEditableState) return
    lastEditableState = isEditable
    if (!isEditable) {
      cancelResize()
      removeHandles()
    } else if (handleElements.size === 0) {
      attachHandles()
    }
  }

  if (editor.isEditable) attachHandles()
  lastEditableState = editor.isEditable
  editor.on('update', onEditorUpdate)

  return {
    dom: container,
    update(updatedNode) {
      if (updatedNode.type !== currentNode.type) return false
      currentNode = updatedNode
      const extensionAttributes = editor.extensionManager.attributes.filter(
        (attribute) => attribute.type === updatedNode.type.name,
      )
      const nextHTMLAttributes = getRenderedAttributes(updatedNode, extensionAttributes)
      Object.keys(previousHTMLAttributes).forEach((key) => {
        if (!managedAttributes.has(key) && !(key in nextHTMLAttributes)) img.removeAttribute(key)
      })
      Object.entries(nextHTMLAttributes).forEach(([key, value]) => {
        if (managedAttributes.has(key)) return
        if (value != null) img.setAttribute(key, String(value))
        else img.removeAttribute(key)
      })
      syncImageSource(nextHTMLAttributes.src)
      if (!isResizing) applyNodeSize(updatedNode)
      previousHTMLAttributes = nextHTMLAttributes
      return true
    },
    destroy() {
      cancelResize()
      editor.off('update', onEditorUpdate)
      removeHandles()
      container.remove()
    },
  }
}
