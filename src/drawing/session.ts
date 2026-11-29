import type { Editor } from '@tiptap/core'
import type { DrawingData, DrawingScene } from './model'
import { readDrawing } from './model'
import { findDrawing } from './node'
import { closeHistory } from '@tiptap/pm/history'
import { retainEditorOperation } from '../editor/lifecycle'

const elementsSignature = (scene: DrawingScene) => JSON.stringify([scene.elements, scene.appState])

function sameFiles(a: DrawingScene['files'], b: DrawingScene['files']) {
  if (a === b) return true
  const aKeys = Object.keys(a)
  const bKeys = Object.keys(b)
  if (aKeys.length !== bKeys.length) return false
  for (let i = 0; i < aKeys.length; i++) {
    const key = aKeys[i]
    const fa = a[key]
    const fb = b[key]
    if (fa === fb) continue
    if (
      !fa ||
      !fb ||
      fa.id !== fb.id ||
      fa.mimeType !== fb.mimeType ||
      fa.created !== fb.created ||
      fa.dataURL !== fb.dataURL
    )
      return false
  }
  return true
}

/** A session belongs to one editor and one block. It never follows active-note state. */
export class DrawingSession {
  private alive = true
  private cachedRaw: unknown = Symbol()
  private cachedData: DrawingData | null = null
  private lastScene: DrawingScene | null = null
  private lastElementsSignature = ''
  private lastFiles: DrawingScene['files'] = {}
  private timer?: ReturnType<typeof setTimeout>
  private previewJob?: Promise<void>
  private release: () => void
  previewError = ''
  constructor(
    readonly editor: Editor,
    readonly id: string,
    private exportPreview: (scene: DrawingScene) => Promise<string>,
    private notify: () => void = () => {},
    private persistPreview: (data: DrawingData) => void = () => {},
  ) {
    const initial = this.data!.scene
    this.lastScene = initial
    this.lastElementsSignature = elementsSignature(initial)
    this.lastFiles = initial.files
    this.release = retainEditorOperation(editor)
    editor.view.dispatch(closeHistory(editor.state.tr))
  }
  get data() {
    const raw = findDrawing(this.editor, this.id)?.node.attrs.data
    if (raw === this.cachedRaw) return this.cachedData
    this.cachedRaw = raw
    this.cachedData = readDrawing(raw)
    if (this.cachedData) {
      this.lastScene = this.cachedData.scene
      this.lastElementsSignature = elementsSignature(this.cachedData.scene)
      this.lastFiles = this.cachedData.scene.files
    }
    return this.cachedData
  }
  private write(data: DrawingData) {
    const target = this.alive && findDrawing(this.editor, this.id)
    if (!target) return false
    this.editor.view.dispatch(
      this.editor.state.tr
        .setNodeMarkup(target.pos, undefined, { ...target.node.attrs, data })
        .setMeta('addToHistory', false),
    )
    this.cachedRaw = data
    this.cachedData = data
    return true
  }
  change(scene: DrawingScene) {
    if (!this.alive || this.editor.isDestroyed || !this.editor.isEditable) return false
    const data = this.data
    if (!data || scene === this.lastScene) return false
    const elementsSig = elementsSignature(scene)
    if (elementsSig === this.lastElementsSignature && sameFiles(scene.files, this.lastFiles))
      return false
    const next = { ...data, scene, revision: data.revision + 1 }
    if (!readDrawing(next))
      throw Error(
        'This drawing contains unsupported content. Remove the last added item and try again.',
      )
    if (!this.write(next)) return false
    this.lastScene = scene
    this.lastElementsSignature = elementsSig
    this.lastFiles = scene.files
    this.previewError = ''
    // Throttle, rather than restart on every stroke, so continuous drawing gets previews.
    this.timer ??= setTimeout(() => {
      this.timer = undefined
      void this.flushPreview()
    }, 750)
    return true
  }
  flushPreview = async (): Promise<void> => {
    clearTimeout(this.timer)
    this.timer = undefined
    if (this.previewJob) return this.previewJob
    this.previewJob = this.renderLatest().finally(() => {
      this.previewJob = undefined
    })
    return this.previewJob
  }
  private async renderLatest() {
    while (this.alive) {
      const data = this.data
      if (!data || data.previewRevision === data.revision) return
      try {
        const preview = await (data.scene.elements.some((element) => !element.isDeleted)
          ? this.exportPreview(data.scene)
          : Promise.resolve(null))
        const current = this.data
        if (this.alive && current?.revision === data.revision) {
          const rendered = { ...current, preview, previewRevision: current.revision }
          this.write(rendered)
          this.persistPreview(rendered)
          this.previewError = ''
          return
        }
      } catch {
        this.previewError =
          'The preview could not be created. The drawing remains editable; check its save status above.'
        return
      } finally {
        this.notify()
      }
    }
  }
  dispose() {
    this.alive = false
    clearTimeout(this.timer)
    this.release()
  }
}
