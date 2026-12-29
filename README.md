# ChromeProxy Fix

فیکس سریع مشکل «کروم اینترنت نداره ولی بقیه برنامه‌ها وصلن» بعد از نصب یا حذف VPN.

Fixes "Chrome has no internet while other apps work" (ERR_PROXY_CONNECTION_FAILED) caused by proxy leftovers from a VPN.

## استفاده / Usage
1. فایل `ChromeProxy.bat` رو دانلود کن.
2. روش دو بار کلیک کن. اگه ادمین نبود، Enter و بعد Yes.
3. کروم رو باز کن و Restore رو بزن.

## چیکار می‌کنه / What it does
- Reset WinHTTP proxy
- Disable the user's WinINET proxy and remove AutoConfigURL (PAC)
- Find Chrome proxy policies and remove them only if you say Y
- Flush DNS
- Ask before closing Chrome
- Optional Winsock reset
- Internet test + log file next to the script

## امنیت / Safety
فقط از دستورهای خود ویندوز استفاده می‌کنه (netsh, reg, ipconfig). چیزی دانلود نمی‌کنه و اطلاعاتی جایی نمی‌فرسته. هیستوری و کوکی‌ها پاک نمی‌شن. کدش رو قبل از اجرا با Notepad ببین.

Uses only built-in Windows tools. Downloads nothing, sends nothing, does not clear history or cookies.
