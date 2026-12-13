import { Vector2, Vector3 } from "three";

const svgNS = "http://www.w3.org/2000/svg";

// Screen-space annotations stay legible at any scale. Choose the outside
// edges of the plate in projection, including when looking from below.
export function createDimensions(edit) {
  const layer = document.getElementById("dimensions");
  const lines = document.createElementNS(svgNS, "svg");
  lines.innerHTML = `<defs><marker id="arrow" orient="auto-start-reverse" markerUnits="userSpaceOnUse"
    markerWidth="8" markerHeight="7" refX="8" refY="3.5">
    <path d="M0 1 8 3.5 0 6Z" fill="currentColor"/></marker></defs>`;
  layer.append(lines);
  const labels = ["length", "width", "thickness"].map(key => {
    const group = document.createElementNS(svgNS, "g");
    group.innerHTML = `<path/><path marker-start="url(#arrow)" marker-end="url(#arrow)"/>`;
    lines.append(group);
    const label = document.createElement("button");
    label.onclick = () => edit(key);
    label.title = "Edit " + key;
    layer.append(label);
    return { group, label, key };
  });

  return (camera, w, h, values) => {
    layer.hidden = !values;
    if (!values) return;
    const corners = Array.from({ length: 8 }, (_, mask) => {
      const p = new Vector3(...values.slice(0, 3).map((size, i) => (mask & (1 << i) ? 0.5 : -0.5) * size));
      p.project(camera);
      return new Vector2((p.x + 1) * w / 2, (1 - p.y) * h / 2);
    });
    const offset = Math.max(23, Math.min(48, Math.min(w, h) * 0.058));
    const occupied = [];
    labels.forEach(({ group, label, key }, index) => {
      const bit = 1 << index;
      const direction = corners[bit].clone().sub(corners[0]);
      const normal = new Vector2(-direction.y, direction.x).normalize();
      // Prefer the two lower edges and the leftmost vertical edge.
      if (index === 2 ? normal.x > 0 : normal.y < -0.001 || (Math.abs(normal.y) < 0.001 && normal.x < 0)) {
        normal.negate();
      }
      const start = corners.filter((_, i) => !(i & bit)).reduce((a, b) =>
        a.dot(normal) > b.dot(normal) ? a : b);
      const end = start.clone().add(direction);
      const mid = start.clone().lerp(end, 0.5).addScaledVector(normal, offset);
      const hide = direction.length() < (index === 2 ? 32 : 65)
        || mid.x < 29 || mid.x > w - 29 || mid.y < 19 || mid.y > h - 19
        || (mid.y > h - (h < 450 ? 69 : 90) && Math.abs(mid.x - w / 2) < 208)
        || (mid.y < 85 && (mid.x < 170 || mid.x > w - 120))
        || occupied.some(point => Math.abs(mid.x - point.x) < 62 && Math.abs(mid.y - point.y) < 30);
      group.style.display = hide ? "none" : "";
      label.hidden = hide;
      if (hide) return;
      occupied.push(mid);
      const xy = (v, d) => `${v.x + normal.x * d} ${v.y + normal.y * d}`;
      group.firstChild.setAttribute("d", [start, end].map(p => `M${xy(p, 5)}L${xy(p, offset + 7)}`).join(""));
      group.lastChild.setAttribute("d", `M${xy(start, offset)}L${xy(end, offset)}`);
      label.style.left = mid.x + "px";
      label.style.top = mid.y + "px";
      if (label.dataset.value !== String(values[index])) {
        label.dataset.value = values[index];
        label.innerHTML = `${values[index]}<span>mm</span>`;
        label.ariaLabel = `Edit ${key}, ${values[index]} mm`;
      }
    });
  };
}

export function createAxis() {
  const root = document.getElementById("axis");
  const drawing = root.querySelector("svg");
  const axes = Array.from(root.querySelectorAll("button"), (button, i) => {
    const tail = document.createElementNS(svgNS, "path");
    tail.setAttribute("stroke", "#b1b9c5");
    tail.setAttribute("stroke-width", "1.25");
    const line = document.createElementNS(svgNS, "path");
    const end = document.createElementNS(svgNS, "circle");
    end.setAttribute("r", 3);
    end.setAttribute("fill", "#b1b9c5");
    drawing.append(tail, line, end);
    const color = ["#e25b57", "#2caa76", "#4285e9"][i];
    button.style.backgroundColor = color;
    line.setAttribute("stroke", color);
    return { button, tail, line, end };
  });
  return camera => {
    axes.forEach(({ button, tail, line, end }, i) => {
      const basis = new Vector3().setComponent(i, 1).transformDirection(camera.matrixWorldInverse);
      const x = basis.x * 37;
      const y = -basis.y * 37;
      tail.setAttribute("d", `M48 48l${-x * 0.75} ${-y * 0.75}`);
      line.setAttribute("d", `M48 48l${x} ${y}`);
      end.setAttribute("cx", 48 - x * 0.75);
      end.setAttribute("cy", 48 - y * 0.75);
      button.style.left = (48 + x) / 0.96 + "%";
      button.style.top = (48 + y) / 0.96 + "%";
      button.style.zIndex = Math.round(2 + basis.z);
    });
  };
}
