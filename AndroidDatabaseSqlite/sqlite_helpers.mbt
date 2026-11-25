///|
/// - **Overlay**: raii-async

///|
/// Typed SQL parameter or query result column value.
#derive(Eq, Debug)
pub(all) enum SqlValue {
  Null
  Int(Int64)
  Float(Double)
  Text(String)
  Blob(Bytes)
}

///|
pub impl Show for SqlValue with output(self, logger) {
  match self {
    Null => logger.write_string("Null")
    Int(v) => logger.write_string("Int(" + v.to_string() + ")")
    Float(v) => logger.write_string("Float(" + v.to_string() + ")")
    Text(s) => logger.write_string("Text(" + s + ")")
    Blob(b) => logger.write_string("Blob(" + b.length().to_string() + " bytes)")
  }
}

///|
pub extend SqlValue with Eq::{equal, not_equal}

///|
pub extend SqlValue with @debug.Debug::{to_repr}

///|
pub extend SqlValue with Show::{output, to_string}

///|
/// Construct a `SqlValue::Blob` directly from a `BytesView`.
pub fn SqlValue::from_bytes_view(view : BytesView) -> SqlValue {
  SqlValue::Blob(view.to_owned())
}

///|
/// High-level handle to an Android `android.database.sqlite.SQLiteDatabase`.
pub struct Database {
  priv db : SQLiteDatabase
  priv mut closed : Bool
}

///|
/// High-level prepared statement wrapping `android.database.sqlite.SQLiteStatement`.
pub struct Statement {
  priv stmt : SQLiteStatement
  priv mut closed : Bool
}

///|
fn open_database_flags(read_only : Bool, create_if_missing : Bool) -> Int {
  if read_only {
    SQLiteDatabase_OPEN_READONLY
  } else if create_if_missing {
    SQLiteDatabase_OPEN_READWRITE | SQLiteDatabase_CREATE_IF_NECESSARY
  } else {
    SQLiteDatabase_OPEN_READWRITE
  }
}

///|
fn bind_program_params(
  program : SQLiteProgram,
  params : ArrayView[SqlValue],
) -> Unit raise @JniRuntime.JniError {
  program.clear_bindings()
  @JniRuntime.check_jni()
  for i in 0..<params.length() {
    let idx = i + 1
    match params[i] {
      Null => program.bind_null(idx)
      Int(v) => program.bind_long(idx, v)
      Float(v) => program.bind_double(idx, v)
      Text(s) => program.bind_string(idx, s)
      Blob(b) => {
        let arr = match @JniRuntime.JByteArray::from_bytes(b) {
          Some(a) => a
          None => raise @JniRuntime.Missing
        }
        program.bind_blob(idx, arr)
      }
    }
    @JniRuntime.check_jni()
  }
}

///|
/// Wrap an existing `SQLiteDatabase` handle (for example from `SQLiteOpenHelper`).
pub fn Database::from_sqlite_database(db : SQLiteDatabase) -> Database {
  { db, closed: false }
}

///|
/// Return the underlying `SQLiteDatabase` handle.
pub fn Database::raw(self : Database) -> SQLiteDatabase {
  self.db
}

///|
/// Return `true` when the database has not been closed and is open on Android.
pub fn Database::is_open(self : Database) -> Bool {
  if !@JniRuntime.is_android() || self.closed {
    return false
  }
  self.db.is_open()
}

///|
/// Open an in-memory SQLite database (`SQLiteDatabase::create(None)`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Database::open_memory() -> Database raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let db = SQLiteDatabase::create((None : SQLiteDatabase_CursorFactory?))
  @JniRuntime.check_jni()
  { db, closed: false }
}

///|
/// Open a file-backed SQLite database at `path` (`SQLiteDatabase::open_database`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Database::open_file(
  path : String,
  read_only? : Bool = false,
  create_if_missing? : Bool = true,
) -> Database raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let flags = open_database_flags(read_only, create_if_missing)
  let db = match
    SQLiteDatabase::open_database(
      path,
      (None : SQLiteDatabase_CursorFactory?),
      flags,
    ) {
    Some(d) => d
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  @JniRuntime.check_jni()
  { db, closed: false }
}

///|
/// Close the database idempotently. Safe no-op on non-Android hosts.
pub fn Database::close(self : Database) -> Unit {
  if !@JniRuntime.is_android() || self.closed {
    return
  }
  self.closed = true
  self.db.close()
  @JniRuntime.check_jni() catch {
    _ => ()
  }
}

///|
/// Execute a non-query SQL statement without parameters (`SQLiteDatabase::exec_sql`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Database::exec(
  self : Database,
  sql : String,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.db.exec_sql(sql)
  @JniRuntime.check_jni()
}

///|
/// Compile a SQL statement into a reusable `Statement` (`SQLiteDatabase::compile_statement`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Database::prepare(
  self : Database,
  sql : String,
) -> Statement raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stmt = match self.db.compile_statement(sql) {
    Some(s) => s
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  @JniRuntime.check_jni()
  { stmt, closed: false }
}

///|
/// Begin an exclusive SQLite transaction (`SQLiteDatabase::begin_transaction`).
pub fn Database::begin_transaction(
  self : Database,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.db.begin_transaction()
  @JniRuntime.check_jni()
}

///|
/// Mark the current transaction as successful (`SQLiteDatabase::set_transaction_successful`).
pub fn Database::set_transaction_successful(
  self : Database,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.db.set_transaction_successful()
  @JniRuntime.check_jni()
}

///|
/// End the current transaction (`SQLiteDatabase::end_transaction`), committing if
/// `set_transaction_successful()` was called or rolling back otherwise.
pub fn Database::end_transaction(
  self : Database,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.db.end_transaction()
  @JniRuntime.check_jni()
}

///|
/// Run `f` inside a transaction, committing on success and rolling back on error.
pub fn[T] Database::with_transaction(
  self : Database,
  f : (Database) -> T raise,
) -> T raise {
  self.begin_transaction()
  errdefer {
    self.end_transaction() catch {
      _ => ()
    }
  }
  let result = f(self)
  self.set_transaction_successful()
  self.end_transaction()
  result
}

///|
/// Execute a parameterized non-query SQL statement (`INSERT`, `UPDATE`, `DELETE`, DDL).
pub fn Database::exec_params(
  self : Database,
  sql : String,
  params : ArrayView[SqlValue],
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stmt = self.prepare(sql)
  defer stmt.close()
  stmt.bind(params)
  stmt.execute()
}

///|
/// Execute a `SELECT` query with optional typed `params` and materialize all rows as
/// `Array[(column_name, SqlValue)]`.
///
/// Uses `SQLiteDatabase_CursorFactory` with `SQLiteDatabase::raw_query_with_factory`
/// when `params` is non-empty so `Null`, `Int`, `Float`, `Text`, and `Blob` bind with
/// native SQLite types on API 33+.
pub fn Database::query_rows(
  self : Database,
  sql : String,
  params? : ArrayView[SqlValue] = [],
) -> Array[Array[(String, SqlValue)]] raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.db.validate_sql(sql, (None : @AndroidOs.CancellationSignal?))
  @JniRuntime.check_jni()
  let cursor = if params.is_empty() {
    self.db.raw_query(sql, None)
  } else {
    let factory = SQLiteDatabase_CursorFactory::implement(fn(
      _db,
      driver,
      edit_table,
      query,
    ) raise {
      let q = match query {
        Some(q) => q
        None => raise @JniRuntime.Missing
      }
      let drv = match driver {
        Some(d) => d
        None => raise @JniRuntime.Missing
      }
      bind_program_params(q.as_sq_lite_program(), params)
      Some(
        SQLiteCursor::new_sq_lite_cursor_driver_string_sq_lite_query(
          drv,
          edit_table.unwrap_or(""),
          q,
        ).as_cursor(),
      )
    })
    self.db.raw_query_with_factory(Some(factory), sql, None, "")
  }
  @JniRuntime.check_jni()
  defer cursor.close()
  let rows : Array[Array[(String, SqlValue)]] = []
  if cursor.move_to_first() {
    let col_count = cursor.column_count()
    let col_names : Array[String] = Array::makei(col_count, fn(i) {
      cursor.get_column_name(i).unwrap_or("")
    })
    while true {
      let row : Array[(String, SqlValue)] = []
      for i in 0..<col_count {
        let val : SqlValue = match cursor.get_type(i) {
          t if t == @AndroidDatabase.Cursor_FIELD_TYPE_NULL => SqlValue::Null
          t if t == @AndroidDatabase.Cursor_FIELD_TYPE_INTEGER =>
            SqlValue::Int(cursor.get_long(i))
          t if t == @AndroidDatabase.Cursor_FIELD_TYPE_FLOAT =>
            SqlValue::Float(cursor.get_double(i))
          t if t == @AndroidDatabase.Cursor_FIELD_TYPE_STRING =>
            match cursor.get_string(i) {
              Some(s) => SqlValue::Text(s)
              None => SqlValue::Null
            }
          t if t == @AndroidDatabase.Cursor_FIELD_TYPE_BLOB =>
            match cursor.get_blob(i) {
              Some(arr) => SqlValue::Blob(arr.to_bytes())
              None => SqlValue::Null
            }
          _ => SqlValue::Null
        }
        row.push((col_names[i], val))
      }
      rows.push(row)
      if !cursor.move_to_next() {
        break
      }
    }
  }
  @JniRuntime.check_jni()
  rows
}

///|
/// Execute a `SELECT` query and return at most the first row, or `None` when empty.
pub fn Database::query_one(
  self : Database,
  sql : String,
  params? : ArrayView[SqlValue] = [],
) -> Array[(String, SqlValue)]? raise @JniRuntime.JniError {
  let rows = self.query_rows(sql, params~)
  if rows.length() > 0 {
    Some(rows[0])
  } else {
    None
  }
}

///|
/// Wrap an existing `SQLiteStatement` handle.
pub fn Statement::from_sqlite_statement(stmt : SQLiteStatement) -> Statement {
  { stmt, closed: false }
}

///|
/// Return the underlying `SQLiteStatement`.
pub fn Statement::raw(self : Statement) -> SQLiteStatement {
  self.stmt
}

///|
/// Clear prior bindings and bind `params` (1-indexed) to this prepared statement.
pub fn Statement::bind(
  self : Statement,
  params : ArrayView[SqlValue],
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  bind_program_params(self.stmt.as_sq_lite_program(), params)
}

///|
/// Bind a `BytesView` blob parameter (1-indexed) directly without copying
/// into an intermediate `Bytes`.
pub fn Statement::bind_blob_view(
  self : Statement,
  index : Int,
  value : BytesView,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let arr = match @JniRuntime.JByteArray::from_bytes_view(value) {
    Some(a) => a
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  self.stmt.bind_blob(index, arr)
  @JniRuntime.check_jni()
}

///|
/// Clear all bound parameters on this statement.
pub fn Statement::clear_bindings(
  self : Statement,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.stmt.clear_bindings()
  @JniRuntime.check_jni()
}

///|
/// Execute the prepared statement (`SQLiteStatement::execute`).
pub fn Statement::execute(self : Statement) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.stmt.execute()
  @JniRuntime.check_jni()
}

///|
/// Execute an `INSERT` statement and return the inserted row ID, or `-1L` on failure.
pub fn Statement::execute_insert(
  self : Statement,
) -> Int64 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let row_id = self.stmt.execute_insert()
  @JniRuntime.check_jni()
  row_id
}

///|
/// Execute an `UPDATE` or `DELETE` statement and return the number of affected rows.
pub fn Statement::execute_update_delete(
  self : Statement,
) -> Int raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let count = self.stmt.execute_update_delete()
  @JniRuntime.check_jni()
  count
}

///|
/// Execute a statement returning a 1x1 integer value (`SQLiteStatement::simple_query_for_long`).
pub fn Statement::query_long(
  self : Statement,
) -> Int64 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let val = self.stmt.simple_query_for_long()
  @JniRuntime.check_jni()
  val
}

///|
/// Execute a statement returning a 1x1 string value (`SQLiteStatement::simple_query_for_string`).
pub fn Statement::query_string(
  self : Statement,
) -> String? raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let val = self.stmt.simple_query_for_string()
  @JniRuntime.check_jni()
  val
}

///|
/// Close the prepared statement idempotently. Safe no-op on non-Android hosts.
pub fn Statement::close(self : Statement) -> Unit {
  if !@JniRuntime.is_android() || self.closed {
    return
  }
  self.closed = true
  self.stmt.close()
  @JniRuntime.check_jni() catch {
    _ => ()
  }
}
