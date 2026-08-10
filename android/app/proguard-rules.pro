# ProGuard / R8 rules for calTracker dependencies

# Tink & Flutter Secure Storage annotations
-dontwarn javax.annotation.Nullable
-dontwarn javax.annotation.concurrent.GuardedBy
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**

# Keep models for sqflite & json serialization if needed
-keepclassmembers class * {
    *** fromJson(...);
    *** toJson(...);
}
