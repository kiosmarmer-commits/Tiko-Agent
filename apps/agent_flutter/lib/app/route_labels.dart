import '../l10n/generated/app_localizations.dart';
import 'app_routes.dart';

/// Label route terlokalisasi — sumber tunggal untuk rail desktop, bottom bar
/// mobile, halaman More, dan command palette. Sebelumnya label diambil dari
/// konstanta English di [kAppRoutes] sehingga nav tidak mengikuti locale.
String routeLabel(AppLocalizations loc, AppRoute route) => switch (route) {
      AppRoute.chat => loc.navRouteChat,
      AppRoute.dashboard => loc.navRouteDashboard,
      AppRoute.approvals => loc.navRouteApprovals,
      AppRoute.surfaces => loc.navRouteSurfaces,
      AppRoute.sessions => loc.navRouteSessions,
      AppRoute.tasks => loc.navRouteTasks,
      AppRoute.skills => loc.navRouteSkills,
      AppRoute.training => loc.navRouteTraining,
      AppRoute.bots => loc.navRouteBots,
      AppRoute.teams => loc.navRouteTeams,
      AppRoute.swarm => loc.navRouteSwarm,
      AppRoute.mcpMarketplace => loc.navRouteMcpMarketplace,
      AppRoute.research => loc.navRouteResearch,
      AppRoute.providers => loc.navRouteProviders,
      AppRoute.plugins => loc.navRoutePlugins,
      AppRoute.channels => loc.navRouteChannels,
      AppRoute.smartHome => loc.navRouteSmartHome,
      AppRoute.automations => loc.navRouteAutomations,
      AppRoute.security => loc.navRouteSecurity,
      AppRoute.audit => loc.navRouteAudit,
      AppRoute.governance => loc.navRouteGovernance,
      AppRoute.deviceAuth => loc.navRouteDeviceAuth,
      AppRoute.artifacts => loc.navRouteArtifacts,
      AppRoute.runs => loc.navRouteRuns,
      AppRoute.mission => loc.navRouteMission,
      AppRoute.missionBoard => loc.navRouteMissionBoard,
      AppRoute.memory => loc.navRouteMemory,
      AppRoute.events => loc.navRouteEvents,
      AppRoute.logs => loc.navRouteLogs,
      AppRoute.hooks => loc.navRouteHooks,
      AppRoute.toolHooks => loc.navRouteToolHooks,
      AppRoute.agentConfig => loc.navRouteAgentConfig,
      AppRoute.integrations => loc.navRouteIntegrations,
      AppRoute.listingDraft => loc.navRouteListingDraft,
      AppRoute.lessons => loc.navRouteLessons,
      AppRoute.settings => loc.navRouteSettings,
    };

/// Label grup navigasi terlokalisasi; fallback ke kunci internal untuk grup
/// yang belum dipetakan (fail-open tampilan, bukan crash).
String sectionLabel(AppLocalizations loc, String section) => switch (section) {
      'Workspace' => loc.navSectionWorkspace,
      'Agents' => loc.navSectionAgents,
      'Knowledge' => loc.navSectionKnowledge,
      'Connections' => loc.navSectionConnections,
      'Control' => loc.navSectionControl,
      'Settings' => loc.navSectionSettings,
      _ => section,
    };
