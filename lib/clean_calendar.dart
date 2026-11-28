import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'i18n.dart';
import 'models.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Vue mois du journal, construite uniquement à partir des horodatages réels
/// de l'historique et du journal natif. Aucune journée n'est remplie avec une
/// valeur inventée.
class CleanCalendar extends StatefulWidget {
  final List<FreedCleanEntry> entries;
  final List<CleanLogEntry> logs;

  const CleanCalendar({
    super.key,
    required this.entries,
    required this.logs,
  });

  @override
  State<CleanCalendar> createState() => _CleanCalendarState();
}

class _CleanCalendarState extends State<CleanCalendar> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  void _move(int delta) {
    HapticSettings.tap();
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
  }

  /// Le journal natif n'enregistre pas l'année (« dd/MM HH:mm:ss »).
  /// L'année courante est utilisée pour l'affichage, sans inventer d'entrée.
  DateTime? _logDay(CleanLogEntry entry) {
    final parts = entry.time.split(' ');
    if (parts.isEmpty) return null;
    final dateParts = parts.first.split('/');
    if (dateParts.length != 2) return null;
    final day = int.tryParse(dateParts[0]);
    final month = int.tryParse(dateParts[1]);
    if (day == null || month == null) return null;
    final parsed = DateTime(_month.year, month, day);
    if (parsed.month != month || parsed.day != day) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  List<FreedCleanEntry> _cleanOn(DateTime day) => widget.entries.where((e) {
        return e.at.year == day.year &&
            e.at.month == day.month &&
            e.at.day == day.day;
      }).toList();

  List<CleanLogEntry> _logsOn(DateTime day) => widget.logs.where((e) {
        final at = _logDay(e);
        return at != null && at == day;
      }).toList();

  Future<void> _showDay(DateTime day) async {
    HapticSettings.tap();
    final cleans = _cleanOn(day);
    final logs = _logsOn(day);
    final bytes = cleans.fold<int>(0, (sum, e) => sum + e.freedBytes);
    final files = cleans.fold<int>(0, (sum, e) => sum + e.deletedFiles);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '${day.day}/${day.month}/${day.year}',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cleans.isEmpty && logs.isEmpty)
                Text(
                  tr('Aucune donnée pour ce jour'),
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.muted(context),
                  ),
                ),
              if (cleans.isNotEmpty)
                Text(
                  '${cleans.length} nettoyage(s) · '
                  '${formatBytes(bytes)} · $files fichier(s)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary(context),
                  ),
                ),
              for (final e in cleans)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${e.at.hour.toString().padLeft(2, '0')}:'
                    '${e.at.minute.toString().padLeft(2, '0')} · '
                    '${formatBytes(e.freedBytes)} · ${e.deletedFiles} fichier(s)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              for (final e in logs)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${e.time} · ${e.action} · ${e.detail}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          AccessibleButton(
            label: tr('Fermer'),
            icon: Icons.close,
            filled: false,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty && widget.logs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          tr('Aucun nettoyage pour le moment'),
          style: TextStyle(fontSize: 13, color: AppColors.muted(context)),
        ),
      );
    }

    final first = DateTime(_month.year, _month.month);
    final length = DateTime(_month.year, _month.month + 1, 0).day;
    // Lundi = 0 : les cases sont alignées sur une semaine lundi/dimanche.
    final offset = (first.weekday - 1) % 7;
    final weekDays = LanguageSettings.isArabic
        ? const <String>['أ', 'إ', 'ث', 'ر', 'خ', 'ج', 'س']
        : const <String>['L', 'M', 'M', 'J', 'V', 'S', 'D'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AccessibleIconButton(
              icon: Icons.chevron_left,
              label: '${tr('Retour')} : mois précédent',
              onPressed: () => _move(-1),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  '${monthLabel(_month.month)} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink(context),
                  ),
                ),
              ),
            ),
            AccessibleIconButton(
              icon: Icons.chevron_right,
              label: 'Mois suivant',
              onPressed: () => _move(1),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final label in weekDays)
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted(context),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var start = 0; start < offset + length; start += 7)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _dayCell(start + column, offset, length),
                ),
            ],
          ),
      ],
    );
  }

  Widget _dayCell(int index, int offset, int length) {
    if (index < offset || index >= offset + length) {
      return const SizedBox(height: 48);
    }
    final day = DateTime(_month.year, _month.month, index - offset + 1);
    final cleans = _cleanOn(day);
    final logs = _logsOn(day);
    final bytes = cleans.fold<int>(0, (sum, e) => sum + e.freedBytes);
    final hasData = cleans.isNotEmpty || logs.isNotEmpty;
    final label = '${day.day}/${day.month}/${day.year} : '
        '${cleans.length} nettoyage(s)${bytes > 0 ? ', ${formatBytes(bytes)}' : ''}';
    return Semantics(
      button: hasData,
      enabled: hasData,
      label: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          height: 48,
          child: InkWell(
            onTap: hasData ? () => _showDay(day) : null,
            child: Container(
              margin: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: hasData
                    ? AppColors.primary(context).withAlpha(
                        AppColors.highContrast(context) ? 255 : 46)
                    : AppColors.surface(context),
                border: Border.all(
                  color: hasData
                      ? AppColors.primary(context)
                      : AppColors.outline(context),
                  width: AppColors.highContrast(context) ? 2.5 : 1,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: hasData ? FontWeight.w800 : FontWeight.normal,
                    color: hasData && AppColors.highContrast(context)
                        ? AppColors.onPrimary(context)
                        : AppColors.ink(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
