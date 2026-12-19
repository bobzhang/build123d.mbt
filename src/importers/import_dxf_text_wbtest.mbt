///|
fn dxf_entity(kind : String, tags : Array[(Int32, String)]) -> DxfEntity {
  { kind, tags: tags.map(t => { code: t.0, value: t.1, }), vertices: [], }
}

///|
test "process_text uses the align point" {
  let entity = dxf_entity("TEXT", [
    (1, "Aligned"),
    (40, "2.0"),
    (72, "1"),
    (73, "3"),
    (10, "0"),
    (20, "0"),
    (30, "0"),
    (11, "5"),
    (21, "6"),
    (31, "0"),
  ])
  let text = process_text(entity)
  inspect(text.text_align, content="(<TextAlign.CENTER>, <TextAlign.TOP>)")
  let p = text.location().position()
  assert_true(p.x == 5.0 && p.y == 6.0 && p.z == 0.0)
}

///|
test "process_mtext alignment and text" {
  let entity = dxf_entity("MTEXT", [
    (1, "Fallback"),
    (40, "2.0"),
    (71, "7"),
    (10, "1"),
    (20, "2"),
    (30, "0"),
  ])
  let text = process_mtext(entity)
  assert_eq(text.txt, "Fallback")
  inspect(text.text_align, content="(<TextAlign.LEFT>, <TextAlign.BOTTOM>)")
  let first = dxf_entity("MTEXT", [(1, "x"), (40, "2.0")])
  inspect(
    process_mtext(first).text_align,
    content="(<TextAlign.LEFT>, <TextAlign.TOPFIRSTLINE>)",
  )
}

///|
test "mtext_plain_text" {
  inspect(
    mtext_plain_text(
      "{\\fArial|b1;Bold} line\\Pnext\\~word \\S1^2; \\H2.5x;big \\\\ \\{x\\}",
    ),
    content="Bold line\nnext word 1/2 big \\ {x}",
  )
}
