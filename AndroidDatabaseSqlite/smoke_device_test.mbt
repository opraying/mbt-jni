///|
/// port-status: smoke
test "AndroidDatabaseSqlite Database, Statement, SqlValue, and transactions roundtrip" {
  if !@JniHarness.on_device() {
    return
  }
  let db = @AndroidDatabaseSqlite.Database::open_memory()
  defer db.close()
  assert_true(db.is_open())

  db.exec(
    "CREATE TABLE items (id INTEGER PRIMARY KEY, count INTEGER, score REAL, label TEXT, raw BLOB, note TEXT)",
  )

  db.exec_params(
    "INSERT INTO items (id, count, score, label, raw, note) VALUES (?, ?, ?, ?, ?, ?)",
    [
      @AndroidDatabaseSqlite.SqlValue::Int(1L),
      @AndroidDatabaseSqlite.SqlValue::Int(42L),
      @AndroidDatabaseSqlite.SqlValue::Float(3.25),
      @AndroidDatabaseSqlite.SqlValue::Text("alpha"),
      @AndroidDatabaseSqlite.SqlValue::Blob(b"\x00\x01\xfe\xff"),
      @AndroidDatabaseSqlite.SqlValue::Null,
    ],
  )

  let ins = db.prepare(
    "INSERT INTO items (count, score, label, raw, note) VALUES (?, ?, ?, ?, ?)",
  )
  defer ins.close()
  ins.bind([
    @AndroidDatabaseSqlite.SqlValue::Int(99L),
    @AndroidDatabaseSqlite.SqlValue::Float(1.5),
    @AndroidDatabaseSqlite.SqlValue::Text("beta"),
    @AndroidDatabaseSqlite.SqlValue::Blob(b"ok"),
    @AndroidDatabaseSqlite.SqlValue::Text("present"),
  ])
  let inserted_id = ins.execute_insert()
  assert_eq(inserted_id, 2L)

  let view_ins = db.prepare(
    "INSERT INTO items (count, score, label, raw, note) VALUES (?, ?, ?, ?, ?)",
  )
  defer view_ins.close()
  view_ins.bind([
    @AndroidDatabaseSqlite.SqlValue::Int(100L),
    @AndroidDatabaseSqlite.SqlValue::Float(2.5),
    @AndroidDatabaseSqlite.SqlValue::Text("gamma"),
    @AndroidDatabaseSqlite.SqlValue::Null,
    @AndroidDatabaseSqlite.SqlValue::Null,
  ])
  view_ins.bind_blob_view(4, b"\xaa\xbb\xcc\xdd\xee"[1:4])
  assert_eq(view_ins.execute_insert(), 3L)
  let view_row = db.query_one("SELECT raw FROM items WHERE id = ?", params=[
    @AndroidDatabaseSqlite.SqlValue::Int(3L),
  ])
  assert_eq(view_row, Some([("raw", @AndroidDatabaseSqlite.SqlValue::Blob(b"\xbb\xcc\xdd"))]))

  let count_stmt = db.prepare("SELECT COUNT(*) FROM items WHERE count >= ?")
  defer count_stmt.close()
  count_stmt.bind([@AndroidDatabaseSqlite.SqlValue::Int(40L)])
  assert_eq(count_stmt.query_long(), 2L)

  let rows = db.query_rows(
    "SELECT id, count, score, label, raw, note FROM items WHERE id = ? ORDER BY id",
    params=[@AndroidDatabaseSqlite.SqlValue::Int(1L)],
  )
  assert_eq(rows.length(), 1)
  assert_eq(rows[0], [
    ("id", @AndroidDatabaseSqlite.SqlValue::Int(1L)),
    ("count", @AndroidDatabaseSqlite.SqlValue::Int(42L)),
    ("score", @AndroidDatabaseSqlite.SqlValue::Float(3.25)),
    ("label", @AndroidDatabaseSqlite.SqlValue::Text("alpha")),
    ("raw", @AndroidDatabaseSqlite.SqlValue::Blob(b"\x00\x01\xfe\xff")),
    ("note", @AndroidDatabaseSqlite.SqlValue::Null),
  ])

  // Transaction rollback test
  db.begin_transaction()
  db.exec_params("DELETE FROM items WHERE id = ?", [
    @AndroidDatabaseSqlite.SqlValue::Int(2L),
  ])
  db.end_transaction()
  assert_eq(count_stmt.query_long(), 2L)

  // Transaction commit test
  db.begin_transaction()
  let upd = db.prepare("UPDATE items SET label = ? WHERE id = ?")
  defer upd.close()
  upd.bind([
    @AndroidDatabaseSqlite.SqlValue::Text("beta-2"),
    @AndroidDatabaseSqlite.SqlValue::Int(2L),
  ])
  assert_eq(upd.execute_update_delete(), 1)
  db.set_transaction_successful()
  db.end_transaction()

  let label_stmt = db.prepare("SELECT label FROM items WHERE id = ?")
  defer label_stmt.close()
  label_stmt.bind([@AndroidDatabaseSqlite.SqlValue::Int(2L)])
  assert_eq(label_stmt.query_string(), Some("beta-2"))

  // Invalid SQL raises JniError cleanly instead of aborting
  let mut failed = false
  try {
    ignore(db.query_rows("SELECT * FROM missing_table_xyz"))
  } catch {
    _ => failed = true
  }
  assert_true(failed)
}
