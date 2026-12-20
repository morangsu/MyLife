# ONNX Runtime 的 Java/JNI 桥通过类名与 native 方法名反射查找类；
# release 的 R8 混淆/裁剪会导致 OrtSession.run 在真机 SIGABRT（java_class == null）。
-keep class ai.onnxruntime.** { *; }
-keepclassmembers class ai.onnxruntime.** { native <methods>; }
