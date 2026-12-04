// The platform, store and analytics names, traced in Minecraft2.exe
// (formats/s2/bindings.md "No-ops and constants", "Past CaveWonders"): no-ops
// and constants a PC build without a store answers.
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

// alloc-setup: binds once; its closures are what the scripts call.
void bindPlatformApi(LuaContext ctx) {
  final b = ctx.api.tracedIn(GameExe.minecraft2);

  // Analytics_RecordEvent: takes its arguments and returns nothing in the
  // shipped exe (formats/s2/bindings.md, "Past CaveWonders").
  b('Analytics_RecordEvent', (L) {
    L.setTop(0);
    return 0;
  });

  // The adapter's dedicated memory in MB: a fixed 8 GB card for every
  // player (a ruling); Game.lua only tests it against 1024.
  b('PlatformGetGPUMemory', (L) {
    L.setTop(0);
    L.push(8192.0);
    return 1;
  });

  // Flushes the engine's performance monitor, which the port has none of.
  b('FlushPerformanceMonitor', (L) {
    L.setTop(0);
    return 0;
  });

  // GameMode returns its arguments unchanged, in both exes
  // [ORACLE ep101 adv_forestTreehouse].
  ctx.api.bind('GameMode', (L) => L.getTop());

  // Social.lua's boot hands the Facebook app id and permissions over; the
  // exe keeps each string in its Facebook object for a login the port
  // leaves offline, and returns nothing (formats/s2/bindings.md,
  // "Facebook").
  for (final n in const ['FacebookSetAppId', 'FacebookSetPermissions']) {
    b(n, (L) {
      L.setTop(0);
      return 0;
    });
  }

  // Functions whose body clears the arguments and returns nothing.
  for (final n in _noOps) {
    b(n, (L) {
      L.setTop(0);
      return 0;
    });
  }
  // Functions whose body clears the arguments and returns a constant.
  for (final MapEntry(key: n, value: v) in _constants.entries) {
    b(n, (L) {
      L.setTop(0);
      L.push(v);
      return 1;
    });
  }
}

/// No-ops in Minecraft2.exe (formats/s2/bindings.md, "No-ops and
/// constants").
const _noOps = [
  'CursorEnableRelativeMode', 'DisableEpisode', 'EffectDevResetEffect',
  'EffectDevToggleFeature', 'EffectEnableDevFeatures', 'EffectGetDevFeatures',
  'IOSStorePurchase', 'IOSStoreRestoreTransactions',
  'IOSStoreSetPaymentQueueCallback', 'IOSStoreVerifyReceipt',
  'PlatformHideActivityIndicator', 'PlatformRatingEventNotify',
  'PlatformRatingSetParameters', 'PlatformRatingSetStrings',
  'PlatformShowActivityIndicator', 'RenderGetDebugRenderModes',
  'SetBlockedAssetLogging', //
];

/// Constant results in Minecraft2.exe (same section).
const _constants = <String, Object?>{
  'BeginOffersEnumeration': false,
  'BeginPurchaseEpisode': false,
  'BeginUpdateEpisodes': false,
  'DlgSetNodeIdle': false,
  'DlgSetObjUserPropsValue': false,
  'EffectHasDeveloperOptions': false,
  'GetEpisodePriceString': false,
  'IOSStoreCanMakePayments': false,
  'InstallEpisode': false,
  'IsEngineWin10': false,
  'IsEpisodeAvailable': false,
  'IsEpisodeDownloaded': false,
  'IsEpisodePurchased': false,
  'IsEpisodeUnlicensed': false,
  'IsEpisodesUpdateAvailable': false,
  'IsStoreEmpty': false,
  'MountAllEpisodes': false,
  'OffersEnumerationReady': false,
  'PlatformCanUserMakePurchases': false,
  'RenderGetDebugRenderEnabled': false,
  'InputHasMouse': true,
  'IsRegistered': true,
  'LocalContentEnumerationReady': true,
  'DlgAddNode': null,
  'DlgCollectAllNodesInChain': null,
  'DlgGetActorAgentNames': null,
  'DlgObjectPropsGetToolProps': null,
  'ResourceGetURL': null,
};
