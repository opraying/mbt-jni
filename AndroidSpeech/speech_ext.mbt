///|
/// - **Overlay**: builder-values

///|
/// Return `true` when Android reports a speech recognition service is available
/// for `ctx` (`SpeechRecognizer.isRecognitionAvailable(ctx)`).
///
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : @AndroidContent.IsContext] is_speech_recognition_available(
  ctx : C,
) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  SpeechRecognizer::is_recognition_available(ctx)
}

///|
/// Build an `ACTION_RECOGNIZE_SPEECH` `@AndroidContent.Intent` pre-populated
/// with common `RecognizerIntent` extras (`EXTRA_LANGUAGE_MODEL`, optional
/// `EXTRA_LANGUAGE`, `EXTRA_PROMPT`, `EXTRA_PARTIAL_RESULTS`,
/// `EXTRA_MAX_RESULTS`, and `EXTRA_PREFER_OFFLINE`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a
/// JVM.
pub fn make_recognizer_intent(
  language_model~ : String = RecognizerIntent_LANGUAGE_MODEL_FREE_FORM,
  language? : String,
  prompt? : String,
  partial_results~ : Bool = false,
  max_results~ : Int32 = 0,
  prefer_offline~ : Bool = false,
) -> @AndroidContent.Intent raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let intent = @AndroidContent.Intent::new_string(
    RecognizerIntent_ACTION_RECOGNIZE_SPEECH,
  )
  ignore(
    intent.put_extra(
      RecognizerIntent_EXTRA_LANGUAGE_MODEL,
      Some(language_model),
    ),
  )
  match language {
    Some(lang) =>
      ignore(intent.put_extra(RecognizerIntent_EXTRA_LANGUAGE, Some(lang)))
    None => ()
  }
  match prompt {
    Some(text) =>
      ignore(intent.put_extra(RecognizerIntent_EXTRA_PROMPT, Some(text)))
    None => ()
  }
  if partial_results {
    ignore(intent.put_extra_bool(RecognizerIntent_EXTRA_PARTIAL_RESULTS, true))
  }
  if max_results > 0 {
    ignore(
      intent.put_extra_int(RecognizerIntent_EXTRA_MAX_RESULTS, max_results),
    )
  }
  if prefer_offline {
    ignore(intent.put_extra_bool(RecognizerIntent_EXTRA_PREFER_OFFLINE, true))
  }
  @JniRuntime.check_jni()
  intent
}
