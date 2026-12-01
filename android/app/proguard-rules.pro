# Keep application entrypoint & Flutter Activity
-keep class com.ikho.mistyforgelabs.** { *; }

# Keep Flutter plugin classes referenced dynamically or via platform channels
-keep class com.llfbandit.record.** { *; }
-keep class com.eyedeadevelopment.fluttertts.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class xyz.luan.audioplayers.** { *; }
-keep class com.gtbluesky.onnxruntime.** { *; }
-keep class ai.onnxruntime.** { *; }
-keep class com.k2fsa.sherpa.** { *; }
-keep class com.google.android.gms.ads.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep AndroidX Room, WorkManager & App Startup classes instantiated via reflection
# (prevents AGP 9 R8 full mode from stripping WorkDatabase_Impl.<init>() and RoomDatabase$Builder.mDatabaseClass)
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class androidx.room.** { *; }
-keep class androidx.work.** { *; }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * implements androidx.startup.Initializer {
    public <init>();
}
