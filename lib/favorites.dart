import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain.dart';

const favoritesKey = 'stasya-favorites-v1';

class Favorites extends ChangeNotifier {
  Favorites(this._prefs)
    : _ids = (_prefs.getStringList(favoritesKey) ?? const <String>[]).toSet();

  final SharedPreferences _prefs;
  final Set<String> _ids;
  bool contains(String id) => _ids.contains(id);

  Future<bool> toggle(String id) async {
    final next = {..._ids};
    if (!next.add(id)) next.remove(id);
    try {
      if (!await _prefs.setStringList(favoritesKey, next.toList()..sort())) {
        return false;
      }
    } catch (_) {
      return false;
    }
    _ids
      ..clear()
      ..addAll(next);
    notifyListeners();
    return true;
  }
}

/// Same local calendar day gives the same pick, even across DST transitions.
(Recipe, List<Method>)? recipeOfDay(Planner planner, DateTime day) {
  final candidates = <(Recipe, List<Method>)>[];
  for (final r in planner.recipes) {
    final methods = r.versions
        .where(
          (m) =>
              !m.needsReview &&
              (planner.equipment.isEmpty ||
                  (planner.equipment.containsAll(m.equipment) &&
                      m.extraEquipment.isEmpty)),
        )
        .toList();
    if (methods.isNotEmpty) candidates.add((r, methods));
  }
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) => a.$1.id.compareTo(b.$1.id));
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2020)).inDays;
  return candidates[days % candidates.length];
}
