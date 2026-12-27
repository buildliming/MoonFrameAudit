///|
test "versioned JSON hides thumbnails by default and uses numeric times" {
  let report = @moonframeaudit.audit(levels([20]), levels([70]))
  let data = report.json()
  let text = data.stringify()
  assert_true(text.contains("moonframeaudit/1"))
  assert_true(text.contains("\"end_ms\":40"))
  assert_false(text.contains("reference_hex"))
  assert_false(text.contains("candidate_hex"))
  let preview = report.json(thumbnails=true).stringify()
  assert_true(preview.contains("\"reference_hex\":\"141414"))
  assert_true(preview.contains("\"candidate_hex\":\"464646"))
}

///|
test "issues-only CSV preserves zero-width anchors and every column" {
  let report = @moonframeaudit.audit(levels([20, 60, 100]), levels([20, 100]))
  let lines = report.csv(issues_only=true).split("\r\n").to_array()
  assert_eq(lines.length(), 3)
  assert_eq(lines[1].to_owned(), "missing,1,2,40,80,1,1,40,40,,,,,")
  assert_eq(lines[0].split(",").count(), 14)
  assert_eq(lines[1].split(",").count(), 14)
}
