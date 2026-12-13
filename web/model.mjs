// The order is the ABI of web_rebuild in src/web/web_stub.c. Units are mm.
export const parameters = [
  { key: "length", label: "Length", min: 20, max: 120, step: 1, group: "Base plate", icon: "plate" },
  { key: "width", label: "Width", min: 20, max: 80, step: 1 },
  { key: "thickness", label: "Thickness", min: 2, max: 30, step: 0.5 },
  { key: "hole", label: "Hole radius", min: 0, max: 15, step: 0.5, group: "Holes & fillets", icon: "hole" },
  { key: "fillet", label: "Top fillet radius", min: 0, max: 6, step: 0.25 },
  { key: "boss", label: "Boss radius", min: 0, max: 20, step: 0.5, group: "Center boss", icon: "boss" },
  { key: "bossHeight", label: "Boss height", min: 0, max: 40, step: 0.5 },
];

export const presets = [
  { name: "Mounting plate", values: [60, 40, 10, 5, 1.5, 8, 10] },
  { name: "Low profile", values: [80, 40, 5, 6, 1, 12, 3] },
  { name: "Tall boss", values: [60, 48, 8, 4, 2, 8, 26] },
  { name: "Flat bracket", values: [90, 32, 8, 6, 2, 0, 0] },
];

export function normalize(value, { min, max, step }) {
  return Math.max(min, Math.min(max, Math.round(value / step) * step));
}

// Each edit works on a new array. Commit a slider gesture only once on change.
export class History {
  current = presets[0];
  undoStack = [];
  redoStack = [];

  commit(next) {
    if (this.current.name === next.name && this.current.values.every((x, i) => x === next.values[i])) return;
    this.undoStack.push(this.current);
    if (this.undoStack.length > 100) this.undoStack.shift();
    this.redoStack.length = 0;
    this.current = next;
  }

  undo() {
    if (!this.undoStack.length) return;
    this.redoStack.push(this.current);
    this.current = this.undoStack.pop();
  }

  redo() {
    if (!this.redoStack.length) return;
    this.undoStack.push(this.current);
    this.current = this.redoStack.pop();
  }
}
