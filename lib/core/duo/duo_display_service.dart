import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Geometry reported by UIKit for the current window.
///
/// [usesVerticalNavigation] comes from `UITraitCollection.verticalBarEdge`.
/// [barFrame] is the system bar region in Flutter view coordinates, already
/// clear of active occlusion and division reserved regions.
@immutable
class DuoDisplayGeometry {
  const DuoDisplayGeometry({
    required this.usesVerticalNavigation,
    required this.verticalBarEdge,
    required this.layoutDirection,
    required this.viewSize,
    required this.safeArea,
    required this.barFrame,
    required this.barExtent,
    required this.occlusionRegions,
    required this.divisionRegions,
  });

  static const inactive = DuoDisplayGeometry(
    usesVerticalNavigation: false,
    verticalBarEdge: 'unspecified',
    layoutDirection: 'ltr',
    viewSize: Size.zero,
    safeArea: EdgeInsets.zero,
    barFrame: null,
    barExtent: 0,
    occlusionRegions: <DuoReservedRegion>[],
    divisionRegions: <DuoReservedRegion>[],
  );

  final bool usesVerticalNavigation;
  final String verticalBarEdge;
  final String layoutDirection;
  final Size viewSize;
  final EdgeInsets safeArea;
  final Rect? barFrame;
  final double barExtent;
  final List<DuoReservedRegion> occlusionRegions;
  final List<DuoReservedRegion> divisionRegions;

  bool get hasBarFrame =>
      barFrame != null && barFrame!.width > 1 && barFrame!.height > 1;

  bool get placesOnRight {
    final frame = barFrame;
    if (frame == null || viewSize.width <= 0) return true;
    return frame.center.dx >= viewSize.width / 2;
  }

  factory DuoDisplayGeometry.fromMap(Map<dynamic, dynamic> raw) {
    Rect? barFrame;
    final frameRaw = raw['barFrame'];
    if (frameRaw is Map) {
      barFrame = _rectFromMap(frameRaw);
    }
    return DuoDisplayGeometry(
      usesVerticalNavigation: raw['usesVerticalNavigation'] == true,
      verticalBarEdge: raw['verticalBarEdge'] as String? ?? 'unspecified',
      layoutDirection: raw['layoutDirection'] as String? ?? 'ltr',
      viewSize: Size(_asDouble(raw['viewWidth']), _asDouble(raw['viewHeight'])),
      safeArea: _insetsFromMap(raw['safeArea']),
      barFrame: barFrame,
      barExtent: _asDouble(raw['barExtent']),
      occlusionRegions: _regionsFrom(raw['occlusionRegions']),
      divisionRegions: _regionsFrom(raw['divisionRegions']),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DuoDisplayGeometry &&
        other.usesVerticalNavigation == usesVerticalNavigation &&
        other.verticalBarEdge == verticalBarEdge &&
        other.layoutDirection == layoutDirection &&
        other.viewSize == viewSize &&
        other.safeArea == safeArea &&
        other.barFrame == barFrame &&
        other.barExtent == barExtent &&
        listEquals(other.occlusionRegions, occlusionRegions) &&
        listEquals(other.divisionRegions, divisionRegions);
  }

  @override
  int get hashCode => Object.hash(
    usesVerticalNavigation,
    verticalBarEdge,
    layoutDirection,
    viewSize,
    safeArea,
    barFrame,
    barExtent,
    Object.hashAll(occlusionRegions),
    Object.hashAll(divisionRegions),
  );
}

@immutable
class DuoReservedRegion {
  const DuoReservedRegion({
    required this.kind,
    required this.id,
    required this.isActive,
    required this.frame,
    required this.margins,
  });

  final String kind;
  final String id;
  final bool isActive;
  final Rect frame;
  final EdgeInsets margins;

  @override
  bool operator ==(Object other) {
    return other is DuoReservedRegion &&
        other.kind == kind &&
        other.id == id &&
        other.isActive == isActive &&
        other.frame == frame &&
        other.margins == margins;
  }

  @override
  int get hashCode => Object.hash(kind, id, isActive, frame, margins);
}

/// One shell tab drawn in the Duo vertical bar.
class DuoNavTab {
  const DuoNavTab({
    required this.label,
    this.icon,
    this.activeIcon,
    this.asset,
  });

  final String label;
  final IconData? icon;
  final IconData? activeIcon;
  final String? asset;
}

/// Shell tabs drawn in the Duo vertical bar. The horizontal bar stays in
/// place on every other device.
class DuoShellTabs {
  DuoShellTabs({
    required this.currentIndex,
    required this.tabs,
    required this.onTabSelected,
  });

  int currentIndex;
  List<DuoNavTab> tabs;
  ValueChanged<int> onTabSelected;
}

class DuoBackAction {
  DuoBackAction({
    required this.onPressed,
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.backgroundColor,
  });

  VoidCallback onPressed;
  IconData icon;
  Color iconColor;
  double iconSize;
  Color backgroundColor;
}

class _ChromeRegistration<T> {
  _ChromeRegistration({required this.route, required this.value});

  Route<dynamic>? route;
  T value;
}

/// iOS display channel plus the tab and back registrations for the top page.
///
/// Android never opens the channel. When the plugin is missing, or UIKit
/// reports no vertical bar edge, [presentsVertically] stays false and the
/// existing horizontal bar and in-page back buttons stay where they are.
class DuoDisplayService extends ChangeNotifier {
  DuoDisplayService._();

  static final DuoDisplayService instance = DuoDisplayService._();

  static const MethodChannel _methodChannel = MethodChannel(
    'com.discountbuddy.iosapp/duo_display',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.discountbuddy.iosapp/duo_display/events',
  );

  DuoDisplayGeometry geometry = DuoDisplayGeometry.inactive;

  bool get presentsVertically =>
      geometry.usesVerticalNavigation && geometry.hasBarFrame;

  final Map<int, _ChromeRegistration<DuoShellTabs>> _shell =
      <int, _ChromeRegistration<DuoShellTabs>>{};
  final Map<int, _ChromeRegistration<DuoBackAction>> _back =
      <int, _ChromeRegistration<DuoBackAction>>{};
  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  int _nextId = 0;
  bool _started = false;
  bool _notifyScheduled = false;
  StreamSubscription<dynamic>? _events;
  String? _lastChromeSignature;

  DuoShellTabs? get activeShellTabs {
    if (!presentsVertically) return null;
    return _activeShell?.value;
  }

  DuoBackAction? get activeBackAction =>
      presentsVertically ? _activeBack?.value : null;

  /// True when this registration is the back control drawn in the vertical bar.
  bool backIsPresented(int id) {
    if (!presentsVertically) return false;
    final active = _activeBack;
    if (active == null) return false;
    return identical(_back[id], active);
  }

  int allocateChromeId() => _nextId++;

  /// Re-evaluate chrome after GetX routing, or when the navigator stack was
  /// not observed yet (common on the first iOS frame).
  void syncNavigationChrome() {
    _notifyIfChromeChanged();
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (!Platform.isIOS) return;

    await _events?.cancel();
    _events = _eventChannel.receiveBroadcastStream().listen(
      _onPayload,
      onError: (Object error) {
        debugPrint('[DuoDisplay] event error: $error');
      },
    );

    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('getGeometry');
      if (raw is Map) _onPayload(raw);
    } on MissingPluginException {
      debugPrint('[DuoDisplay] native plugin unavailable');
    } catch (error) {
      debugPrint('[DuoDisplay] getGeometry failed: $error');
    } finally {
      syncNavigationChrome();
    }
  }

  void upsertShellTabs({
    required int id,
    required Route<dynamic>? route,
    required int currentIndex,
    required List<DuoNavTab> tabs,
    required ValueChanged<int> onTabSelected,
  }) {
    final previous = _shell[id];
    if (previous == null) {
      _shell[id] = _ChromeRegistration(
        route: route,
        value: DuoShellTabs(
          currentIndex: currentIndex,
          tabs: List<DuoNavTab>.of(tabs),
          onTabSelected: onTabSelected,
        ),
      );
      _notifyIfChromeChanged();
      return;
    }
    previous.value.onTabSelected = onTabSelected;
    final changed =
        previous.route != route ||
        previous.value.currentIndex != currentIndex ||
        !_sameTabs(previous.value.tabs, tabs);
    if (!changed) return;
    previous.route = route;
    previous.value.currentIndex = currentIndex;
    previous.value.tabs = List<DuoNavTab>.of(tabs);
    _notifyIfChromeChanged();
  }

  void removeShellTabs(int id) {
    if (_shell.remove(id) != null) _notifyIfChromeChanged();
  }

  void upsertBack({
    required int id,
    required Route<dynamic>? route,
    required VoidCallback onPressed,
    required IconData icon,
    required Color iconColor,
    required double iconSize,
    required Color backgroundColor,
  }) {
    final previous = _back[id];
    if (previous == null) {
      _back[id] = _ChromeRegistration(
        route: route,
        value: DuoBackAction(
          onPressed: onPressed,
          icon: icon,
          iconColor: iconColor,
          iconSize: iconSize,
          backgroundColor: backgroundColor,
        ),
      );
      _notifyIfChromeChanged();
      return;
    }
    previous.value.onPressed = onPressed;
    final changed =
        previous.route != route ||
        previous.value.icon != icon ||
        previous.value.iconColor != iconColor ||
        previous.value.iconSize != iconSize ||
        previous.value.backgroundColor != backgroundColor;
    if (!changed) return;
    previous.route = route;
    previous.value
      ..icon = icon
      ..iconColor = iconColor
      ..iconSize = iconSize
      ..backgroundColor = backgroundColor;
    _notifyIfChromeChanged();
  }

  void removeBack(int id) {
    if (_back.remove(id) != null) _notifyIfChromeChanged();
  }

  void onRoutePushed(Route<dynamic> route) {
    if (!_routes.contains(route)) _routes.add(route);
    _notifyIfChromeChanged();
  }

  void onRouteRemoved(Route<dynamic> route) {
    _routes.remove(route);
    _notifyIfChromeChanged();
  }

  void onRouteReplaced(Route<dynamic>? oldRoute, Route<dynamic>? newRoute) {
    if (oldRoute != null) {
      final index = _routes.lastIndexOf(oldRoute);
      if (index >= 0 && newRoute != null) {
        _routes[index] = newRoute;
      } else {
        _routes.remove(oldRoute);
        if (newRoute != null) _routes.add(newRoute);
      }
    } else if (newRoute != null) {
      _routes.add(newRoute);
    }
    _notifyIfChromeChanged();
  }

  @visibleForTesting
  void debugSetGeometry(DuoDisplayGeometry value) {
    geometry = value;
    _notifyIfChromeChanged();
  }

  @visibleForTesting
  void debugReset() {
    geometry = DuoDisplayGeometry.inactive;
    _shell.clear();
    _back.clear();
    _routes.clear();
    _lastChromeSignature = null;
    _notifyScheduled = false;
    if (hasListeners) notifyListeners();
  }

  Route<dynamic>? get _topPage {
    for (var index = _routes.length - 1; index >= 0; index--) {
      final route = _routes[index];
      if (route is PopupRoute) continue;
      return route;
    }
    return null;
  }

  _ChromeRegistration<DuoShellTabs>? get _activeShell {
    final matches = _matching(_shell.values);
    return matches.isEmpty ? null : matches.last;
  }

  _ChromeRegistration<DuoBackAction>? get _activeBack {
    final matches = _matching(_back.values);
    return matches.isEmpty ? null : matches.last;
  }

  List<_ChromeRegistration<T>> _matching<T>(
    Iterable<_ChromeRegistration<T>> entries,
  ) {
    final top = _topPage;
    if (top == null) {
      // The initial route is not always delivered to [NavigatorObserver.didPush]
      // before the first page publishes its chrome.
      final current = entries
          .where((entry) => entry.route?.isCurrent ?? false)
          .toList();
      if (current.isNotEmpty) return current;
      return entries.where((entry) => entry.route == null).toList();
    }
    return entries.where((entry) => entry.route == top).toList();
  }

  void _onPayload(dynamic raw) {
    if (raw is! Map) return;
    final next = DuoDisplayGeometry.fromMap(raw);
    if (next == geometry) return;
    geometry = next;
    if (kDebugMode) {
      debugPrint(
        '[DuoDisplay] edge=${next.verticalBarEdge} '
        'vertical=${next.usesVerticalNavigation} '
        'bar=${next.barFrame} extent=${next.barExtent} '
        'safe=${next.safeArea}',
      );
    }
    _notifyIfChromeChanged();
  }

  void _notifyIfChromeChanged() {
    final signature = _chromeSignature();
    if (signature == _lastChromeSignature) return;
    _lastChromeSignature = signature;
    _notify();
  }

  String _chromeSignature() {
    final tabs = activeShellTabs;
    final back = activeBackAction;
    final labels = tabs?.tabs.map((tab) => tab.label).join(',') ?? '';
    return [
      presentsVertically,
      geometry.barFrame,
      geometry.placesOnRight,
      tabs?.currentIndex,
      labels,
      back?.icon,
      back?.iconColor,
      back?.backgroundColor,
      _topPage?.hashCode,
    ].join('|');
  }

  void _notify() {
    if (_notifyScheduled) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final duringBuild =
        phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks;
    if (duringBuild) {
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (hasListeners) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }
}

/// Tracks the navigator stack so Duo chrome follows the top full-screen page
/// and stays up when a popup route is presented over it.
class DuoRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    DuoDisplayService.instance.onRoutePushed(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    DuoDisplayService.instance.onRouteRemoved(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    DuoDisplayService.instance.onRouteRemoved(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    DuoDisplayService.instance.onRouteReplaced(oldRoute, newRoute);
  }
}

final DuoRouteObserver duoRouteObserver = DuoRouteObserver();

bool _sameTabs(List<DuoNavTab> a, List<DuoNavTab> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    final left = a[index];
    final right = b[index];
    if (left.label != right.label ||
        left.icon != right.icon ||
        left.activeIcon != right.activeIcon ||
        left.asset != right.asset) {
      return false;
    }
  }
  return true;
}

Rect? _rectFromMap(Map<dynamic, dynamic> raw) {
  final width = _asDouble(raw['width']);
  final height = _asDouble(raw['height']);
  if (width <= 0 || height <= 0) return null;
  return Rect.fromLTWH(_asDouble(raw['x']), _asDouble(raw['y']), width, height);
}

EdgeInsets _insetsFromMap(dynamic raw) {
  if (raw is! Map) return EdgeInsets.zero;
  return EdgeInsets.fromLTRB(
    _asDouble(raw['left']),
    _asDouble(raw['top']),
    _asDouble(raw['right']),
    _asDouble(raw['bottom']),
  );
}

List<DuoReservedRegion> _regionsFrom(dynamic raw) {
  if (raw is! List) return const <DuoReservedRegion>[];
  return [
    for (final item in raw)
      if (item is Map)
        DuoReservedRegion(
          kind: item['kind'] as String? ?? '',
          id: item['id'] as String? ?? '',
          isActive: item['isActive'] == true,
          frame:
              _rectFromMap(item) ??
              Rect.fromLTWH(
                _asDouble(item['x']),
                _asDouble(item['y']),
                _asDouble(item['width']),
                _asDouble(item['height']),
              ),
          margins: EdgeInsets.fromLTRB(
            _asDouble(item['marginLeft']),
            _asDouble(item['marginTop']),
            _asDouble(item['marginRight']),
            _asDouble(item['marginBottom']),
          ),
        ),
  ];
}

double _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return 0;
}
