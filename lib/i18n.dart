import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Langue de l'interface. Le français reste le défaut absolu ; l'arabe est
/// une bascule locale, persistée, sans aucun service en ligne ni dépendance
/// de traduction externe. Aucun identifiant technique ni canal n'est touché.
class LanguageSettings {
  LanguageSettings._();

  static const String prefKey = 'language';
  static const String french = 'fr';
  static const String arabic = 'ar';

  static final ValueNotifier<String> code =
      ValueNotifier<String>(french);

  static bool get isArabic => code.value == arabic;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(prefKey);
      code.value = stored == arabic ? arabic : french;
    } catch (e) {
      debugPrint('LanguageSettings.load: $e');
      code.value = french;
    }
  }

  static Future<void> set(String value) async {
    final next = value == arabic ? arabic : french;
    code.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKey, next);
    } catch (e) {
      debugPrint('LanguageSettings.set: $e');
    }
  }
}

/// Traduction statique, sans dépendance obligatoire. Les clés sont les
/// phrases françaises affichées dans l'application : toute phrase absente du
/// dictionnaire reste en français (jamais de texte inventé).
const Map<String, String> _arabic = <String, String>{
  'Accueil': 'الرئيسية',
  'Processus': 'العمليات',
  'Nettoyage': 'التنظيف',
  'Stockage': 'التخزين',
  'Journal': 'السجل',
  'Outils': 'الأدوات',
  'À propos': 'حول',
  'À propos et mises à jour': 'حول التحديثات',
  'The Golden Clean': 'الذهبي للتنظيف',
  'Tableau de bord': 'لوحة التحكم',
  'Analyse en cours…': 'جارٍ الفحص…',
  'Confirmer le nettoyage': 'تأكيد التنظيف',
  'ANNULER': 'إلغاء',
  'SUPPRIMER': 'حذف',
  'QUITTER': 'خروج',
  'REMPLACER': 'استبدال',
  'IMPORTER': 'استيراد',
  'EXPORTER': 'تصدير',
  'CONTINUER': 'متابعة',
  'Oui': 'نعم',
  'Non': 'لا',
  'Contraste élevé': 'تباين عالٍ',
  'Langue': 'اللغة',
  'Français': 'الفرنسية',
  'Arabe': 'العربية',
  'Camembert des octets libérés': 'مخطط البايتات المحررة',
  'Aucun nettoyage pour le moment': 'لا توجد عمليات تنظيف بعد',
  'Répartition réelle par catégorie': 'التوزيع الفعلي حسب الفئة',
  'Espace libéré au fil des nettoyages': 'المساحة المحررة عبر عمليات التنظيف',
  'Statistiques des 30 derniers jours': 'إحصائيات آخر 30 يوما',
  'Résultat du nettoyage': 'نتيجة التنظيف',
  'Limite honnête': 'حدود واضحة',
  'Calendrier du journal': 'تقويم السجل',
  'Calendrier des nettoyages': 'تقويم عمليات التنظيف',
  'Aucune donnée pour ce jour': 'لا توجد بيانات لهذا اليوم',
  'Rechercher dans le journal': 'البحث في السجل',
  'Exporter le journal': 'تصدير السجل',
  'Journal des nettoyages': 'سجل عمليات التنظيف',
  'Horodatage, action ou détail…': 'الوقت أو الإجراء أو التفصيل…',
  'Toutes': 'الكل',
  'Date': 'التاريخ',
  'Catégorie': 'الفئة',
  'RÉINITIALISER': 'إعادة تعيين',
  'Autres': 'أخرى',
  'Total libéré': 'الإجمالي المحرر',
  'février': 'فبراير',
  'janvier': 'يناير',
  'mars': 'مارس',
  'avril': 'أبريل',
  'mai': 'مايو',
  'juin': 'يونيو',
  'juillet': 'يوليو',
  'août': 'أغسطس',
  'septembre': 'سبتمبر',
  'octobre': 'أكتوبر',
  'novembre': 'نوفمبر',
  'décembre': 'ديسمبر',
  'Apparence': 'المظهر',
  'Taille du texte': 'حجم النص',
  'Mode kiosque': 'وضع الكشك',
  'Confort tactile': 'راحة اللمس',
  'Mode faible encre': 'وضع الحبر الأقل',
  'Réglages · import / export': 'الإعدادات · استيراد / تصدير',
  'Rapport HTML': 'تقرير HTML',
  'Permissions': 'الأذونات',
  'Mises à jour automatiques': 'التحديثات التلقائية',
  'Rechercher manuellement': 'بحث يدوي',
  'VÉRIFIER LES MISES À JOUR': 'التحقق من التحديثات',
  'Historique des versions': 'سجل الإصدارات',
  'Ce que fait cette version': 'ما الذي تفعله هذه النسخة',
  'Règles de sécurité': 'قواعد الأمان',
  'Ce que l’application ne fait pas': 'ما لا تفعله التطبيق',
  'Analyse USB / amovible (SAF)': 'فحص USB / القابل للإزالة (SAF)',
  'CHOISIR UN DOSSIER AMOVIBLE': 'اختيار مجلد قابل للإزالة',
  'ANALYSER': 'فحص',
  'ANNULER L’ANALYSE': 'إلغاء الفحص',
  'SUPPRIMER LA SÉLECTION': 'حذف المحدد',
  'Aucun dossier amovible choisi': 'لم يتم اختيار مجلد قابل للإزالة',
  'Sélectionne au moins un fichier.': 'اختر ملفا واحدا على الأقل.',
  'Statut': 'الحالة',
  'Doublons': 'النسخ المكررة',
  'Gros fichiers': 'الملفات الكبيرة',
  'Whitelist': 'القائمة البيضاء',
  'Quarantaine': 'الحجر الصحي',
  'Confirmer la suppression': 'تأكيد الحذف',
  'Quitter le mode kiosque ?': 'الخروج من وضع الكشك؟',
  'Retour': 'رجوع',
  'Fermer': 'إغلاق',
  'Mois suivant': 'الشهر التالي',
  'GÉNÉRER LE RAPPORT': 'إنشاء التقرير',
  'Hibernation des applications': 'إسبات التطبيقات',
  'QUITTER LE MODE KIOSQUE': 'الخروج من وضع الكشك',
  'Les barres Android et la navigation de l’application réapparaîtront. Le nettoyage et la surveillance ne sont jamais arrêtés.': 'ستعود أشرطة أندرويد وتنقل التطبيق. لا يتوقف التنظيف أو المراقبة أبدا.',
  'Demander confirmation puis quitter le mode kiosque': 'طلب التأكيد ثم الخروج من وضع الكشك',
  'Palette Very High Contrast : fond noir, texte blanc, bordures épaisses. Compatible avec les 4 thèmes.': 'تباين شديد جدا: خلفية سوداء ونص أبيض وحدود سميكة. متوافق مع الأنماط الأربعة.',
  'Le choix est conservé sur le téléphone. Aucune couleur ni police n’est modifiée pour les nettoyages.': 'يُحفظ الاختيار على الهاتف. لا تتغير ألوان أو خطوط عمليات التنظيف.',
  'Le français reste le défaut. L’arabe applique une interface de droite à gauche (RTL), sans toucher aux identifiants ni aux canaux.': 'الفرنسية هي الافتراضية. العربية تجعل الواجهة من اليمين إلى اليسار دون تغيير المعرفات أو القنوات.',
  'Afficher l’interface en français': 'عرض الواجهة بالفرنسية',
  'Afficher l’interface en arabe (RTL)': 'عرض الواجهة بالعربية ( RTL )',
  'Android n’autorise pas l’énumération silencieuse des clés USB. Choisis toi-même un dossier amovible (SD, USB) via le sélecteur Android. Analyse en lecture seule, whitelist stricte des résidus, limite 2000 fichiers, annulation possible. Aucune suppression sans résumé exact et confirmation.': 'لا يسمح أندرويد بتعداد مفاتيح USB تلقائيا. اختر بنفسك مجلدا قابلا للإزالة (SD أو USB) عبر منتقي أندرويد. فحص للقراءة فقط، قائمة بيضاء صارمة للبقايا، حد 2000 ملف، وإمكانية الإلغاء. لا حذف دون ملخص دقيق وتأكيد.',
  'Ouvrir le sélecteur Android SAF': 'فتح منتقي أندرويد SAF',
  'Analyser le dossier choisi en lecture seule': 'فحص المجلد المختار للقراءة فقط',
  'Arrêter l’analyse en cours': 'إيقاف الفحص الجاري',
  'Supprimer après résumé exact et confirmation': 'الحذف بعد ملخص دقيق وتأكيد',
  'Performance en direct': 'الأداء المباشر',
  'Éléments à nettoyer': 'عناصر للتنظيف',
  'Profils personnalisés': 'ملفات مخصصة',
  'Espace interne': 'المساحة الداخلية',
  'Détail par catégorie': 'التفاصيل حسب الفئة',
  'Informations': 'معلومات',
  'Interface sans barres': 'واجهة بدون أشرطة',
  'Retour haptique': 'رد لمسي',
  'Affichage sobre': 'عرض بسيط',
  'Thème personnalisé': 'سمة مخصصة',
  'Accès aux fichiers': 'الوصول إلى الملفات',
  'Accès aux fichiers du téléphone': 'الوصول إلى ملفات الهاتف',
};

/// Traduit une phrase française. Hors arabe, ou phrase absente du
/// dictionnaire, la phrase d'origine est renvoyée telle quelle.
String tr(String french) {
  if (!LanguageSettings.isArabic) return french;
  return _arabic[french] ?? french;
}

/// Mois en arabe, avec repli honnête sur le français si absent.
String monthLabel(int month) {
  const french = <String>[
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  if (month < 1 || month > 12) return '';
  return tr(french[month - 1]);
}
