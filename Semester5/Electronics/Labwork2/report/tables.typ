#let number(v) = {
  let n = int(calc.round(calc.abs(v)*1000))
  let dec = str(calc.rem(n, 1000))
  (if v < 0 and n > 0 { "−" } else { "" }) + str(calc.quo(n, 1000)) + "," + "0" * (3 - dec.len()) + dec
}
#let grid-table(cols, ..items) = table(columns: cols, align: center + horizon, inset: (x: 2.8pt, y: 4.5pt),
  stroke: .4pt + rgb("#86949c"), fill: (_,y) => if y == 0 { rgb("#eaf0f3") }, ..items)
#let comparison(title, heads, theory, measured, dc: none) = block(width: 100%, breakable: false)[
  #align(right, text(size: 10pt, title))
  #set text(size: 10pt)
  #align(center, grid-table(heads.len()+1, table.header([Источник], ..heads),
    [Расчёт], ..theory.map(number), [LTspice #if dc != none [· $5 tau$]], ..measured.map(number),
    ..(if dc == none {()} else {([LTspice · DC], [—], number(dc.first()), [—], number(dc.last()), [—])})))
]
#let sweep(series: true) = {
  let key = if series {"series"} else {"parallel"}
  let calculated = json("calculated.json").at(key)
  let measured = csv("../simulation/data/" + key + "_sweep.csv", row-type: dictionary)
  let fields = if series {("phi","i","ur","uk","uc")} else {("phi","i","il","ic")}
  let mf = if series {("phi_deg","i_A","u_R_V","u_k_V","u_C_V")} else {("phi_deg","i_A","i_1_A","i_2_A")}
  let heads = if series {([$phi$, °],[$I$, А],[$U_(R 1)$, В],[$U_k$, В],[$U_C$, В])} else {([$phi$, °],[$I$, А],[$I_1$, А],[$I_2$, А])}
  let cells = ()
  assert.eq(measured.len(),20)
  for (j,p) in calculated.enumerate() {
    let row = measured.at(j)
    assert(calc.abs(p.f - float(row.f_Hz)) < 0.001)
    cells += (number(p.f),) + fields.map(k => number(p.at(k))) + mf.map(k => number(float(row.at(k))))
  }
  set text(size: if series {10pt} else {10.5pt})
  align(center, table(columns: 2*fields.len()+1, align: center+horizon,
    inset: (x: 4pt,y: 4.5pt), stroke: .35pt + rgb("#8999a3"),
    fill: (_,y) => if y < 2 {rgb("#eaf0f3")} else if y == 11 {rgb("#e3f0e9")},
    table.header(table.cell(rowspan: 2)[$f$, Гц],
      table.cell(colspan: fields.len())[Расчёт], table.cell(colspan: fields.len())[LTspice], ..heads, ..heads),
    ..cells))
}
