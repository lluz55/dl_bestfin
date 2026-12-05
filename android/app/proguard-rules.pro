# google_mlkit_text_recognition referencia as opções de reconhecimento de
# outros idiomas (chinês, devanágari, japonês, coreano). O app empacota só o
# modelo latino (com.google.mlkit:text-recognition), então essas classes não
# existem no APK e o R8 precisa ignorá-las.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
