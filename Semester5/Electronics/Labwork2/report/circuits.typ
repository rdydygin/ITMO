// Последовательная цепь: элементы перечислены по направлению тока.
// Параллельная цепь: Rк и Lк показаны как последовательная модель катушки.
#let path(d) = "<path d='" + d + "'/>"
#let label(x, y, value) = "<text x='" + str(x) + "' y='" + str(y) + "' text-anchor='middle' font-family='Times New Roman' font-size='17' fill='#17252e' stroke='none'>" + value + "</text>"
#let element(kind) = {
  if kind == "C" {
    path("M0 0 H33 M33 -13 V13 M39 -13 V13 M39 0 H72")
  } else if kind == "L" {
    path("M0 0 H12 q0 -15 8 -15 t8 15 q0 -15 8 -15 t8 15 q0 -15 8 -15 t8 15 H72")
  } else {
    path("M0 0 H12 V-6 H60 V6 H12 V0 M60 0 H72")
  }
}
#let source = path("M35 30 V54 M35 90 V112 M31 61 h8 m-4 -4 v8 M31 82 h8") + "<circle cx='35' cy='72' r='18'/>" + label(10,77,"V₁")
#let ground(x) = "<g transform='translate(" + str(x) + ",112)'>" + path("M0 0 V5 M-8 5 H8 M-5 9 H5 M-2 13 H2") + "</g>"
#let drawing(w, h, body, width) = image(bytes("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 " + str(w) + " " + str(h) + "'><g fill='none' stroke='#17252e' stroke-width='1.7' stroke-linejoin='round'>" + body + "</g></svg>"), format: "svg", width: width)
#let circuits-series(parts, width: 76%) = {
  let end = 78 + 72 * parts.len()
  let shape = source + path("M35 30 H78 M48 24 H68 l-5 -3 M68 24 l-5 3") + label(55,18,"i")
  for (j,p) in parts.enumerate() {
    let x = 78 + 72*j
    shape += "<g transform='translate(" + str(x) + ",30)'>" + element(p.first()) + "</g>" + label(x+36, 61, p.last())
  }
  shape += path("M" + str(end) + " 30 h8 V112 H35") + ground(78)
  drawing(end+16,130,shape,width)
}
#let circuits-parallel() = {
  let shape = source + path("M35 30 H316 M35 112 H316 M55 24 H77 l-5 -3 M77 24 l-5 3") + label(63,18,"i")
  for (x,p,q,a,b) in ((155,"R","L","Rк","Lк"), (316,"R","C","R₁","C₁")) {
    shape += "<g transform='translate(" + str(x) + ",30) rotate(90) scale(0.57)'>" + element(p) + "<g transform='translate(72,0)'>" + element(q) + "</g></g>"
    shape += label(x+19,56,a) + label(x+19,97,b)
  }
  shape += path("M130 42 V68 l-4 -6 M130 68 l4 -6 M292 42 V68 l-4 -6 M292 68 l4 -6") + label(115,59,"i₁") + label(278,59,"i₂") + ground(100)
  shape += "<circle cx='155' cy='30' r='2.5' fill='#17252e'/><circle cx='155' cy='112' r='2.5' fill='#17252e'/>"
  drawing(350,130,shape,80%)
}
