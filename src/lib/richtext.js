// Notes are saved as a small, fixed subset of HTML. Everything else is unwrapped or dropped,
// so pasted or stored content can never bring scripts, styles or remote images with it.

const KEEP = { B: 'b', STRONG: 'b', I: 'i', EM: 'i', U: 'u', S: 's', STRIKE: 's', DEL: 's', H1: 'h3', H2: 'h3', H3: 'h3', P: 'p', DIV: 'div', BR: 'br', UL: 'ul', OL: 'ol', LI: 'li', MARK: 'mark' }
const DROP = new Set(['SCRIPT', 'STYLE', 'IFRAME', 'OBJECT', 'EMBED', 'TEMPLATE', 'NOSCRIPT', 'SVG', 'MATH', 'TITLE', 'HEAD', 'META', 'LINK'])

/** An invisible character the editor uses to hold the cursor; never saved. */
export const CURSOR_SPACER = String.fromCharCode(0x200b)

const isHighlight = (node) => {
  const color = node.style?.backgroundColor
  return !!color && color !== 'transparent' && color !== 'rgba(0, 0, 0, 0)'
}

function copy(from, to, doc) {
  for (const node of from.childNodes) {
    if (node.nodeType === 3) {
      to.append(doc.createTextNode(node.nodeValue.replaceAll(CURSOR_SPACER, '')))
      continue
    }
    const name = node.nodeName.toUpperCase()
    if (node.nodeType !== 1 || DROP.has(name)) continue
    const tag = KEEP[name] ?? (isHighlight(node) ? 'mark' : null)
    if (!tag) {
      copy(node, to, doc)
      continue
    }
    const el = doc.createElement(tag)
    if (tag === 'ul' && node.classList.contains('todo')) el.className = 'todo'
    if (tag === 'li' && node.hasAttribute('data-done')) el.setAttribute('data-done', '')
    copy(node, el, doc)
    to.append(el)
  }
}

export function sanitize(html) {
  // DOMParser builds an inert document: nothing in it runs or loads.
  const source = new DOMParser().parseFromString(String(html ?? ''), 'text/html')
  const clean = document.implementation.createHTMLDocument('')
  copy(source.body, clean.body, clean)
  return clean.body.innerHTML
}

export function textToHtml(text) {
  const escape = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
  return String(text ?? '')
    .split(/\r?\n/)
    .map((line) => `<div>${escape(line) || '<br>'}</div>`)
    .join('')
}

/** The note as plain text, with bullets, numbers and checkboxes written out. */
export function htmlToText(html) {
  const body = new DOMParser().parseFromString(sanitize(html), 'text/html').body
  let out = ''
  const newline = () => {
    if (out && !out.endsWith('\n')) out += '\n'
  }
  function walk(node) {
    if (node.nodeType === 3) {
      out += node.nodeValue
      return
    }
    const tag = node.nodeName
    if (tag === 'BR') {
      out += '\n'
      return
    }
    const block = ['DIV', 'P', 'H3', 'UL', 'OL', 'LI'].includes(tag)
    if (block) newline()
    if (tag === 'LI') {
      const list = node.parentElement
      if (list.classList.contains('todo')) out += node.hasAttribute('data-done') ? '[x] ' : '[ ] '
      else if (list.nodeName === 'OL') out += `${[...list.children].indexOf(node) + 1}. `
      else out += '• '
    }
    node.childNodes.forEach(walk)
    // A <br> that only holds an empty line open has already ended it.
    if (block && !(node.lastChild?.nodeName === 'BR')) newline()
  }
  body.childNodes.forEach(walk)
  return out.replace(/\n+$/, '')
}
