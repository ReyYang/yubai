#!/usr/bin/env python3
"""把彩色品牌 SVG 压成一层单色字形，供 App 的模板染色（DSBrandTile 用 .renderingMode(.template)）使用。

模板染色只看透明度：带不透明底板、多色叠层或用白色画镂空的 SVG 会糊成实心块。本脚本按绘制顺序把图形做布尔运算：
- 第一个图形若是包住其余全部图形、自成一色的圆角方块/圆形底板，视为 App 图标底板，丢掉（方块本身已画品牌色），
  与底板同色的后续图形当作镂空；
- 否则近白色图形当作镂空，其余颜色并入字形；不透明度 < 0.6 的阴影层忽略；
- 结果过小（整个被挖空）时退回不处理。
docs/brand-icons/svg/ 保留彩色原稿，Assets.xcassets 里放本脚本的输出。

用法（依赖 picosvg、skia-pathops，pip 安装）：
  python3 scripts/brand-glyphs.py <彩色 SVG 目录> <输出目录>
输出后人工比对一遍再拷进 Sources/YubaiApp/App/Assets.xcassets/Brand-<slug>.imageset/。
"""
import re, sys, glob, os, json
from picosvg.svg import SVG
from picosvg.svg_pathops import skia_path, svg_commands
from picosvg.svg_types import SVGPath
import pathops

def inline_styles(text):
    m = re.search(r'<style[^>]*>(.*?)</style>', text, re.S)
    if not m: return text
    rules = dict(re.findall(r'\.([\w-]+)\s*\{([^}]*)\}', m.group(1)))
    text = text.replace(m.group(0), '')
    def repl(mm):
        decl = rules.get(mm.group(1), '')
        return f'style="{decl.strip()}"'
    text = re.sub(r'class="([\w-]+)"', repl, text)
    return text

def rgb(c, defs):
    c = (c or '').strip()
    if c.startswith('url('):
        gid = c[5:-1]
        stops = defs.get(gid)
        if stops:
            cs = [rgb(s, defs) for s in stops]
            cs = [x for x in cs if x]
            if cs: return tuple(sum(x[i] for x in cs)/len(cs) for i in range(3))
        return (0.5, 0.5, 0.5)
    c = c.lower()
    if c in ('none', ''): return None
    named = {'black': '#000000', 'white': '#ffffff', 'currentcolor': '#000000'}
    c = named.get(c, c)
    m = re.fullmatch(r'#([0-9a-f]{3}|[0-9a-f]{6})', c)
    if m:
        h = m.group(1)
        if len(h) == 3: h = ''.join(ch*2 for ch in h)
        return tuple(int(h[i:i+2], 16)/255 for i in (0, 2, 4))
    m = re.fullmatch(r'rgba?\(([^)]*)\)', c)
    if m:
        p = [float(x.strip().rstrip('%')) for x in m.group(1).split(',')[:3]]
        return tuple(x/255 for x in p)
    return (0, 0, 0)

def lum(c): return 0.2126*c[0] + 0.7152*c[1] + 0.0722*c[2]
def close(a, b, tol=0.12): return max(abs(x-y) for x, y in zip(a, b)) < tol

def shapes(path):
    text = inline_styles(open(path).read())
    svg = SVG.fromstring(text).topicosvg(allow_text=True)
    root = svg.svg_root
    defs = {}
    for g in root.iter():
        tag = g.tag.split('}')[-1]
        if tag in ('linearGradient', 'radialGradient'):
            defs[g.get('id')] = [s.get('stop-color', '#000') for s in g if s.tag.split('}')[-1] == 'stop']
    out = []
    for el in root.iter():
        if el.tag.split('}')[-1] != 'path': continue
        op = float(el.get('opacity', 1)) * float(el.get('fill-opacity', 1))
        a = el.getparent()
        while a is not None:
            op *= float(a.get('opacity', 1)); a = a.getparent()
        color = rgb(el.get('fill', '#000'), defs)
        if color is None: continue
        sp = skia_path(SVGPath(d=el.get('d')).as_cmd_seq(), el.get('fill-rule', 'nonzero'))
        out.append((sp, color, op))
    vb = svg.view_box()
    return out, (vb.x, vb.y, vb.w, vb.h)

def union(a, b): return pathops.op(a, b, pathops.PathOp.UNION)
def diff(a, b): return pathops.op(a, b, pathops.PathOp.DIFFERENCE)

def flatten(path):
    items, vb = shapes(path)
    items = [i for i in items if i[2] >= 0.6]
    x, y, w, h = vb
    def run(plate, body):
        def knock(c):
            if plate is not None: return close(c, plate)
            return lum(c) > 0.9 and max(c) - min(c) < 0.12
        ink = pathops.Path()
        for sp, c, op in body:
            ink = diff(ink, sp) if knock(c) else union(ink, sp)
        return ink
    full = pathops.Path()
    for sp, _, _ in items: full = union(full, sp)
    area = lambda p: abs(p.area)
    ink = None
    # A first shape that holds every other shape, in a colour of its own, is the app-icon plate: the tile
    # already draws it, so only what sits on it is the glyph.
    if len(items) > 1 and items[0][2] >= 0.95:
        b = items[0][0].bounds
        t = 0.02 * max(w, h)
        inside = all(s.bounds[0] >= b[0]-t and s.bounds[1] >= b[1]-t and s.bounds[2] <= b[2]+t and s.bounds[3] <= b[3]+t for s, _, _ in items[1:])
        box = (b[2]-b[0])*(b[3]-b[1])
        p0 = pathops.Path(items[0][0]); p0.simplify()
        big = box >= 0.3*w*h and len(list(p0.contours)) == 1 and abs(p0.area) >= 0.77*box
        if inside and big and any(not close(c, items[0][1]) for _, c, _ in items[1:]):
            cand = run(items[0][1], items[1:])
            if area(cand) >= 0.005 * area(full): ink = cand
    if ink is None:
        ink = run(None, items)
        if area(ink) < 0.05 * max(area(full), 1e-9): ink = full
    ink.simplify()
    return ink, vb, False

def write(ink, vb, dest):
    d = SVGPath.from_commands(svg_commands(ink)).d
    rule = 'evenodd' if ink.fillType in (pathops.FillType.EVEN_ODD,) else 'nonzero'
    x, y, w, h = vb
    fmt = lambda v: ('%.3f' % v).rstrip('0').rstrip('.')
    open(dest, 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{fmt(x)} {fmt(y)} {fmt(w)} {fmt(h)}"><path fill="#000" fill-rule="{rule}" d="{d}"/></svg>\n')

if __name__ == '__main__':
    src, dst = sys.argv[1], sys.argv[2]
    os.makedirs(dst, exist_ok=True)
    for f in sorted(glob.glob(src + '/*.svg')):
        ink, vb, plated = flatten(f)
        write(ink, vb, os.path.join(dst, os.path.basename(f)))
