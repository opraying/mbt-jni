///|
test "open_database_flags maps read_only and create_if_missing cleanly" {
  assert_eq(open_database_flags(true, true), SQLiteDatabase_OPEN_READONLY)
  assert_eq(open_database_flags(true, false), SQLiteDatabase_OPEN_READONLY)
  assert_eq(
    open_database_flags(false, true),
    SQLiteDatabase_OPEN_READWRITE | SQLiteDatabase_CREATE_IF_NECESSARY,
  )
  assert_eq(open_database_flags(false, false), SQLiteDatabase_OPEN_READWRITE)
}
