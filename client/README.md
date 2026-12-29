# کلاینت IDONT (ویندوز و اندروید)

## ویندوز (Setup.exe)
Actions » **Build client app** » Run workflow » platform = `windows`، آدرس پنل را بده و حدود ۱۰ دقیقه بعد `Setup.exe` را از Artifacts بگیر.
اتصال ویندوز از نوع System Proxy است (مرورگر و بیشتر برنامه‌ها)، نه VPN کامل.

## دکمه‌ی ساخت داخل پنل
پنل » مدیریت کلاینت » ریپو و یک Fine-grained token فقط برای همان ریپو با دسترسی Actions: Read and write.

## ساخت APK با GitHub
1. کل پروژه (شامل پوشه‌ی `.github`) را روی ریپوی خودت push کن.
2. برای امضای ثابت، یک بار کلید بساز و در Settings » Secrets » Actions ذخیره کن:

       keytool -genkeypair -keystore idont.jks -alias idont -keyalg RSA -keysize 2048 -validity 10000
       base64 -w0 idont.jks      # مقدار KEYSTORE_BASE64

   سپس `KEYSTORE_PASSWORD` و `KEY_ALIAS` (= idont). فایل کلید را جای امن نگه دار و commit نکن.
3. Actions » **Build client APK** » Run workflow: اسم، Package id، آدرس پنل و آیکن.
4. APK از بخش Artifacts دانلود می‌شود (`arm64-v8a` برای بیشتر گوشی‌ها).

رنگ، اسم داخل اپ، لوگو، پیام و لینک پشتیبانی از صفحه‌ی «اپلیکیشن کلاینت» پنل عوض می‌شوند و بیلد دوباره لازم ندارند.
