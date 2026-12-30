# NIGHTMARE

لعبة رعب بمنظور الشخص الأول — Godot 4.6.2، مصيّر Compatibility، مصممة للهاتف بالعرض.

## البنية
- `scripts/game.gd` سير اللعبة والقوائم والإعدادات والجودة
- `scripts/player.gd` الحركة والكشاف والتفاعل والرمي
- `scripts/monster.gd` الذكاء الاصطناعي (دورية، تحقيق، بحث، صراخ، مطاردة، هجوم) وتحميل المجسم
- `scripts/touch_ui.gd` عصا وأزرار متعددة اللمس
- `scripts/house.gd` البيت (أو `haunted_mansion.glb`) ، `scripts/world.gd` الغابة والمخيم والبوابة
- `scripts/nav.gd` شبكة ملاحة من الفيزياء ، `scripts/door.gd` ، `item.gd` ، `generator.gd` ، `lib.gd` ، `settings.gd`
- `tools/` بناء الوحش المؤقت، تجهيز الأصل، فحص GLB
- `assets/user/` ملفاتك الأصلية (انظر الملف هناك)

## تصدير Android (لم يُختبر هنا)
1. ثبّت Android SDK وJDK 17 وقوالب تصدير Godot 4.6.2، واضبط مساراتها في Editor Settings.
2. أضف إعداد Android كما في `android_export/export_presets.android.cfg.example`.
3. `godot --headless --export-debug "Android" android_export/nightmare.apk`

الاتجاه (sensor landscape) وضغط ETC2/ASTC وزر الرجوع (إيقاف مؤقت) مضبوطة في المشروع.

## الأصول
المصادر والتراخيص في `ASSETS.md` (خامات ومجسمات Poly Haven برخصة CC0، أصوات ElevenLabs، صورتا الغصن والعشب مولّدتان).
الوحش المؤقت والبيت المؤقت صُنعا بالكود وBlender.
