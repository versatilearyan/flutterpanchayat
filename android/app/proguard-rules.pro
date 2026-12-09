# Release shrinking (R8). Keep what native libraries reach by reflection or JNI.

# LiveKit voice (WebRTC is called from native code)
-keep class org.webrtc.** { *; }
-keep class io.livekit.** { *; }
-dontwarn org.webrtc.**

# Google sign-in / Credential Manager
-keep class com.google.android.libraries.identity.googleid.** { *; }
-keep class androidx.credentials.** { *; }
-dontwarn androidx.credentials.**

# Play Billing
-keep class com.android.vending.billing.** { *; }

# Our own background voice service (started by name from the manifest)
-keep class world.panchayat.panchayat.** { *; }

# Flutter deferred components are not used; silence Play Core warnings
-dontwarn com.google.android.play.core.**
