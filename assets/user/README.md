# ضع ملفاتك الأصلية هنا (لا تُعدَّل أبداً)

| الملف | ماذا يحدث عند وضعه |
|---|---|
| `creepy_monster.glb` | جهّزه أولاً: `blender -b --python tools/rig_monster.py -- assets/user/creepy_monster.glb` ينتج `creepy_monster_rigged.glb` دون تغيير الأصل. اللعبة تفضّل الملف المجهّز. |
| `haunted_mansion.glb` | يحل محل البيت المؤقت: تحجيم تلقائي لمساحة 22×16 م، تصادمات من المجسم، وشبكة ملاحة تُبنى تلقائياً. |
| `soviet.glb` | يوضع في المخيم شرق الغابة. افحصه أولاً: `python3 tools/inspect_glb.py assets/user/soviet.glb`. |

بعد إضافة الملفات: افتح المشروع في Godot (ليستوردها) ثم صدّر.
لم تُستلم أي من هذه الملفات بعد.
