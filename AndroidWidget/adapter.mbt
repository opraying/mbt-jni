///|
/// - **Overlay**: higher-order

///|
/// The process-wide `MbtAdapter`. `getView`'s convert view may be absent;
/// the parent is the `ViewGroup` Java passes in.
pub fn base_adapter(
  get_count : () -> Int32,
  get_item : (Int32) -> @JavaLang.Object?,
  get_item_id : (Int32) -> Int64,
  get_view : (Int32, @AndroidView.View?, @AndroidView.ViewGroup) -> @AndroidView.View?,
) -> BaseAdapter {
  let raw = @JniRuntime.base_adapter(
    get_count,
    fn(index) {
      match get_item(index) {
        None => None
        Some(item) => Some(item.as_jobject())
      }
    },
    get_item_id,
    fn(index, convert, parent) {
      let recycled = match convert {
        None => None
        Some(obj) => Some(@AndroidView.View::from_jobject(obj))
      }
      let group = match parent {
        None => return None
        Some(obj) => @AndroidView.ViewGroup::from_jobject(obj)
      }
      match get_view(index, recycled, group) {
        None => None
        Some(view) => Some(view.as_jobject())
      }
    },
  )
  match raw {
    Some(obj) => BaseAdapter::from_jobject(obj)
    None => {
      @JniRuntime.abort_null()
      BaseAdapter::from_jobject(@JniRuntime.null_object())
    }
  }
}
