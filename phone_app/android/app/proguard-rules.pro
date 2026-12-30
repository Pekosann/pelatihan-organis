# ML Kit text recognition: only the Chinese (+ built-in Latin) model is bundled.
# The plugin also references the other script models; they are never used.
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Keep ML Kit text recognition intact. Without this, R8 shrinking broke the Chinese
# recognizer in release builds: every page failed with a NullPointerException
# ("Attempt to invoke virtual method 'java.lang.Class java.lang.Object.getClass()'").
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_text_recognition.** { *; }
