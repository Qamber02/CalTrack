import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:caltracker/data/db/daos.dart';
import 'package:caltracker/data/db/database_helper.dart';
import 'package:caltracker/data/models/daily_goal.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/profile.dart';
import 'package:caltracker/providers/providers.dart';

/// Exercises the water target against the real SQLite engine and a real
/// [ProviderContainer]. The target lives in `daily_goal`, so every assertion
/// here is about a value surviving a round trip through the database rather
/// than about widget rendering.
late Directory _tempDir;

Future<Database> _openDb(String name) async {
  DatabaseHelper.overridePath = '${_tempDir.path}/$name.db';
  return DatabaseHelper.instance;
}

const Nutrition _target = Nutrition(
  calories: 2200,
  proteinG: 150,
  carbsG: 220,
  fatG: 70,
);

/// Enough of a profile for `dailyGoalProvider` to compute macros and take its
/// row-creation path instead of returning the unsaved fallback goal.
final Profile _profile = Profile(
  age: 30,
  sex: BiologicalSex.male,
  heightCm: 180,
  weightKg: 80,
  targetWeightKg: 75,
  activityLevel: ActivityLevel.moderatelyActive,
  goal: WeightGoal.maintain,
  createdAt: DateTime.parse('2026-08-01T09:00:00'),
);

/// A container with no overrides — the DAOs read through [DatabaseHelper], which
/// the tests have already pointed at a temp file.
///
/// Keeps a permanent listener on [dailyGoalProvider]. Without one,
/// `read(dailyGoalProvider.future)` never completes: Riverpod does not keep an
/// unlistened element alive long enough to emit, so the test hangs rather than
/// failing. The running app always has a widget watching, so this stands in for
/// that subscription.
ProviderContainer _container({String? date}) {
  final ProviderContainer container = ProviderContainer();
  addTearDown(container.dispose);
  if (date != null) {
    container.read(selectedDateProvider.notifier).state = date;
  }
  final ProviderSubscription<AsyncValue<DailyGoal>> sub =
      container.listen(dailyGoalProvider, (_, __) {}, fireImmediately: true);
  addTearDown(sub.close);
  return container;
}

/// Awaits the goal for the current date, then the microtask queue, so
/// [waterTargetProvider] has re-derived before it is read.
Future<void> _settleGoal(ProviderContainer container) async {
  await container.read(dailyGoalProvider.future);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    _tempDir = await Directory.systemTemp.createTemp('caltracker_water_');
    DatabaseHelper.resetForTest();
  });

  tearDown(() async {
    DatabaseHelper.resetForTest();
    if (await _tempDir.exists()) {
      await _tempDir.delete(recursive: true);
    }
  });

  group('DailyGoalDao.setWaterTarget', () {
    // Both directions, because asserting only that `true` stays `true` is
    // vacuous: a write that force-sets isCustom would pass it. The false case is
    // the one that matters — flipping an auto-computed day to "custom" is what
    // makes a future recompute pass skip it and strand stale macro targets.
    for (final bool seeded in <bool>[false, true]) {
      test('changes only waterMl, leaving macros and isCustom=$seeded intact',
          () async {
        await _openDb('preserve_$seeded');
        final DailyGoalDao dao = DailyGoalDao();
        await dao.saveGoal(
          DailyGoal(
            date: '2026-08-11',
            target: _target,
            waterMl: 2500,
            isCustom: seeded,
          ),
        );

        expect(await dao.setWaterTarget('2026-08-11', 3200), isTrue);

        final DailyGoal? stored = await dao.getGoalForDate('2026-08-11');
        expect(stored!.waterMl, 3200);
        // saveGoal is a whole-row REPLACE; a read-modify-write here would be one
        // forgotten field away from resetting the user's macro targets.
        expect(stored.target.calories, 2200);
        expect(stored.target.proteinG, 150);
        expect(stored.target.carbsG, 220);
        expect(stored.target.fatG, 70);
        expect(
          stored.isCustom,
          seeded,
          reason: 'isCustom tracks macro overrides, not the water goal',
        );
      });
    }

    test('reports false instead of inserting when the day has no goal',
        () async {
      await _openDb('missing');
      final DailyGoalDao dao = DailyGoalDao();

      expect(await dao.setWaterTarget('2026-08-11', 3000), isFalse);
      expect(
        await dao.getGoalForDate('2026-08-11'),
        isNull,
        reason: 'a DAO cannot seed a goal — it has no profile to compute '
            'macros from, and a row with zeroed macros would look real',
      );
    });

    test('clamps out-of-range values at the storage boundary', () async {
      await _openDb('clamp');
      final DailyGoalDao dao = DailyGoalDao();
      await dao.saveGoal(const DailyGoal(date: '2026-08-11', target: _target));

      await dao.setWaterTarget('2026-08-11', 0);
      expect(
        (await dao.getGoalForDate('2026-08-11'))!.waterMl,
        kMinWaterTargetMl,
        reason: 'zero reaches the dashboard as a divisor',
      );

      await dao.setWaterTarget('2026-08-11', 999999);
      expect(
        (await dao.getGoalForDate('2026-08-11'))!.waterMl,
        kMaxWaterTargetMl,
      );

      await dao.setWaterTarget('2026-08-11', -500);
      expect(
        (await dao.getGoalForDate('2026-08-11'))!.waterMl,
        kMinWaterTargetMl,
      );
    });

    test('concurrent writes cannot lose one another', () async {
      await _openDb('concurrent');
      final DailyGoalDao dao = DailyGoalDao();
      await dao.saveGoal(const DailyGoal(date: '2026-08-11', target: _target));

      // Column-scoped UPDATEs serialise; a read-modify-write would let the
      // slower reader overwrite the faster writer with a stale row.
      await Future.wait<bool>(<Future<bool>>[
        dao.setWaterTarget('2026-08-11', 2600),
        dao.setWaterTarget('2026-08-11', 2700),
        dao.setWaterTarget('2026-08-11', 2800),
      ]);

      final DailyGoal? stored = await dao.getGoalForDate('2026-08-11');
      expect(<int>[2600, 2700, 2800], contains(stored!.waterMl));
      expect(
        stored.target.calories,
        2200,
        reason: 'no interleaving may corrupt the macro columns',
      );
    });
  });

  group('getMostRecentGoalBefore', () {
    test('finds the closest earlier day, not the earliest', () async {
      await _openDb('recent');
      final DailyGoalDao dao = DailyGoalDao();
      await dao.saveGoal(
        const DailyGoal(date: '2026-08-01', target: _target, waterMl: 2000),
      );
      await dao.saveGoal(
        const DailyGoal(date: '2026-08-09', target: _target, waterMl: 3300),
      );
      await dao.saveGoal(
        const DailyGoal(date: '2026-08-20', target: _target, waterMl: 4000),
      );

      final DailyGoal? found = await dao.getMostRecentGoalBefore('2026-08-11');
      expect(found!.date, '2026-08-09');
      expect(
        found.waterMl,
        3300,
        reason: 'YYYY-MM-DD sorts chronologically, and a later row must not '
            'be carried backwards',
      );
    });

    test('returns null on the first day ever logged', () async {
      await _openDb('first_day');
      expect(
        await DailyGoalDao().getMostRecentGoalBefore('2026-08-11'),
        isNull,
      );
    });
  });

  group('waterTargetProvider', () {
    test('reads the stored target rather than the hardcoded constant',
        () async {
      await _openDb('reads_stored');
      await DailyGoalDao().saveGoal(
        const DailyGoal(date: '2026-08-11', target: _target, waterMl: 3750),
      );

      final ProviderContainer container = _container(date: '2026-08-11');
      await _settleGoal(container);

      expect(container.read(waterTargetProvider), 3750);
      expect(container.read(waterTargetProvider), isNot(kDefaultWaterTargetMl));
    });

    test('falls back to the default while the goal is still loading', () async {
      await _openDb('loading');
      final ProviderContainer container = _container(date: '2026-08-11');

      // Read before awaiting: the dashboard renders a frame in this state and
      // needs a finite denominator, not a null.
      expect(container.read(waterTargetProvider), kDefaultWaterTargetMl);
    });

    test('tracks the selected date', () async {
      await _openDb('per_date');
      final DailyGoalDao dao = DailyGoalDao();
      await dao.saveGoal(
        const DailyGoal(date: '2026-08-10', target: _target, waterMl: 2100),
      );
      await dao.saveGoal(
        const DailyGoal(date: '2026-08-11', target: _target, waterMl: 3900),
      );

      final ProviderContainer container = _container(date: '2026-08-10');
      await _settleGoal(container);
      expect(container.read(waterTargetProvider), 2100);

      container.read(selectedDateProvider.notifier).state = '2026-08-11';
      await _settleGoal(container);
      expect(container.read(waterTargetProvider), 3900);
    });
  });

  group('WaterTargetController', () {
    test('persists a new target and refreshes the reader', () async {
      await _openDb('persist');
      await DailyGoalDao().saveGoal(
        const DailyGoal(date: '2026-08-11', target: _target, waterMl: 2500),
      );

      final ProviderContainer container = _container(date: '2026-08-11');
      await _settleGoal(container);

      final int stored =
          await container.read(waterTargetControllerProvider).setTarget(3400);
      expect(stored, 3400);

      await _settleGoal(container);
      expect(
        container.read(waterTargetProvider),
        3400,
        reason: 'invalidating dailyGoalProvider must re-derive the target',
      );

      // And it is on disk, not just in provider state.
      expect(
        (await DailyGoalDao().getGoalForDate('2026-08-11'))!.waterMl,
        3400,
      );
    });

    test('returns the clamped value it actually stored', () async {
      await _openDb('clamped_return');
      await DailyGoalDao()
          .saveGoal(const DailyGoal(date: '2026-08-11', target: _target));

      final ProviderContainer container = _container(date: '2026-08-11');
      await _settleGoal(container);

      expect(
        await container.read(waterTargetControllerProvider).setTarget(50),
        kMinWaterTargetMl,
        reason: 'the caller needs the stored value to render, not its input',
      );
    });

    test('seeds a goal row when the day has none', () async {
      await _openDb('seeds');
      final ProviderContainer container = _container(date: '2026-08-11');

      final int stored =
          await container.read(waterTargetControllerProvider).setTarget(3100);

      expect(stored, 3100);
      final DailyGoal? row = await DailyGoalDao().getGoalForDate('2026-08-11');
      expect(
        row,
        isNotNull,
        reason: 'the setter must not silently no-op pre-onboarding',
      );
      expect(row!.waterMl, 3100);
    });
  });

  group('a user-set target survives the day rolling over', () {
    test('a new day inherits the previous target instead of the default',
        () async {
      await _openDb('carry_forward');
      final DailyGoalDao dao = DailyGoalDao();

      // Yesterday, the user raised their target.
      await dao.saveGoal(
        const DailyGoal(
          date: '2026-08-10',
          target: _target,
          waterMl: 3500,
          isCustom: true,
        ),
      );

      // A profile must exist, or dailyGoalProvider returns the unsaved fallback
      // and never reaches the row-creation path being tested.
      await ProfileDao().saveProfile(_profile);

      final ProviderContainer container = _container(date: '2026-08-11');
      await container.read(profileProvider.notifier).loadProfile();
      await _settleGoal(container);

      expect(
        container.read(waterTargetProvider),
        3500,
        reason: 'the target reset to 2500 every midnight — the column was '
            'written correctly and still lost the value',
      );
    });
  });
}
