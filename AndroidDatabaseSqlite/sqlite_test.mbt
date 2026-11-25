///|
test "SqlValue equality and show" {
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::Null,
    @AndroidDatabaseSqlite.SqlValue::Null,
  )
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::Int(42L),
    @AndroidDatabaseSqlite.SqlValue::Int(42L),
  )
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::Float(3.5),
    @AndroidDatabaseSqlite.SqlValue::Float(3.5),
  )
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::Text("hi"),
    @AndroidDatabaseSqlite.SqlValue::Text("hi"),
  )
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::Blob(b"\x01\x02"),
    @AndroidDatabaseSqlite.SqlValue::Blob(b"\x01\x02"),
  )
  assert_eq(
    @AndroidDatabaseSqlite.SqlValue::from_bytes_view(b"\x00\x01\x02\x03"[1:3]),
    @AndroidDatabaseSqlite.SqlValue::Blob(b"\x01\x02"),
  )
  assert_not_eq(
    @AndroidDatabaseSqlite.SqlValue::Int(1L),
    @AndroidDatabaseSqlite.SqlValue::Text("1"),
  )
}

///|
test "Database and Statement helpers fail safely with unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut checks = 0
  try {
    ignore(@AndroidDatabaseSqlite.Database::open_memory())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidDatabaseSqlite.Database::open_file("/tmp/nonexistent.db"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }

  let db = @AndroidDatabaseSqlite.Database::from_sqlite_database(
    @AndroidDatabaseSqlite.SQLiteDatabase::from_jobject(@JniRuntime.null_object()),
  )
  assert_true(!db.is_open())
  db.close()

  try {
    db.exec("SELECT 1")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(db.prepare("SELECT ?"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    db.begin_transaction()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    db.set_transaction_successful()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    db.end_transaction()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    db.exec_params("INSERT INTO t VALUES (?)", [
      @AndroidDatabaseSqlite.SqlValue::Int(1L),
    ])
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(
      db.query_rows("SELECT ?", params=[
        @AndroidDatabaseSqlite.SqlValue::Text("a"),
      ]),
    )
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }

  let stmt = @AndroidDatabaseSqlite.Statement::from_sqlite_statement(
    @AndroidDatabaseSqlite.SQLiteStatement::from_jobject(
      @JniRuntime.null_object(),
    ),
  )
  stmt.close()
  try {
    stmt.bind([@AndroidDatabaseSqlite.SqlValue::Null])
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    stmt.execute()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(stmt.execute_insert())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(stmt.execute_update_delete())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(stmt.query_long())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(stmt.query_string())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    stmt.bind_blob_view(1, b"\x00\x01\x02\x03"[1:3])
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 16)
}
