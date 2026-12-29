"""Apply app id, name and signing to the Android project made by `flutter create`."""

import os
import re
from pathlib import Path
from xml.sax.saxutils import quoteattr

app_id = os.environ["APP_ID"]
if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", app_id):
    raise SystemExit("APP_ID must look like com.example.vpn")

gradle = Path("android/app/build.gradle.kts")
text = gradle.read_text()
text, count = re.subn(r'applicationId = "[^"]+"', f'applicationId = "{app_id}"', text)
text, sdk = re.subn(r"minSdk = [\w.]+", "minSdk = 23", text)
if not count or not sdk:
    raise SystemExit("Unexpected Gradle file from this Flutter version")
text += "\nandroid {\n    packaging { jniLibs { useLegacyPackaging = true } }\n}\n"
if Path("android/idont.jks").exists():
    text += """
android {
    signingConfigs {
        create("idont") {
            storeFile = file("../idont.jks")
            storePassword = System.getenv("KEYSTORE_PASSWORD")
            keyAlias = System.getenv("KEY_ALIAS")
            keyPassword = System.getenv("KEYSTORE_PASSWORD")
        }
    }
    buildTypes { getByName("release") { signingConfig = signingConfigs.getByName("idont") } }
}
"""
# Needed by flutter_local_notifications.
text += """
android {
    compileOptions { isCoreLibraryDesugaringEnabled = true }
}
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
"""
gradle.write_text(text)

manifest = Path("android/app/src/main/AndroidManifest.xml")
xml = manifest.read_text()
label = quoteattr(os.environ["APP_NAME"].lstrip("@?"))
xml = re.sub(r'android:label="[^"]*"', lambda _: f"android:label={label}", xml, count=1)
permissions = "".join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in ("INTERNET", "CAMERA", "POST_NOTIFICATIONS"))
xml = xml.replace("    <application", permissions + "    <application", 1)
manifest.write_text(xml)
