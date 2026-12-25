import '../ui/icons/tiko_icon.dart';

/// Single route map (GUI-P0-01): desktop rail, mobile bottom bar and the
/// mobile More page all derive their destinations from [kAppRoutes] so labels
/// and structure cannot drift between Android, desktop and web.
enum AppRoute {
  chat,
  dashboard,
  approvals,
  surfaces,
  sessions,
  tasks,
  skills,
  training,
  bots,
  teams,
  swarm,
  mcpMarketplace,
  research,
  providers,
  plugins,
  channels,
  smartHome,
  automations,
  security,
  audit,
  governance,
  deviceAuth,
  artifacts,
  runs,
  mission,
  missionBoard,
  memory,
  events,
  logs,
  hooks,
  toolHooks,
  agentConfig,
  integrations,
  listingDraft,
  lessons,
  settings,
}

class AppRouteInfo {
  const AppRouteInfo(
    this.route,
    this.label,
    this.icon, {
    this.primaryOnMobile = true,
    this.section = 'Workspace',
    this.shortLabel,
  });

  final AppRoute route;
  final String label;
  final TikoGlyph icon;

  /// Primary routes appear in the mobile bottom navigation bar; the rest are
  /// grouped under the mobile "More" entry.
  final bool primaryOnMobile;

  /// Presentation group used by the compact desktop sidebar. This does not
  /// change route identity or runtime behaviour.
  final String section;

  /// Short label for narrow navigation surfaces. The full [label] remains
  /// available in page headers, menus and accessibility labels.
  final String? shortLabel;

  String get navigationLabel => shortLabel ?? label;
}

const List<AppRouteInfo> kAppRoutes = [
  AppRouteInfo(
    AppRoute.chat,
    'Chat',
    TikoGlyph.chat,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.dashboard,
    'Workspace',
    TikoGlyph.workspace,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.approvals,
    'Approvals',
    TikoGlyph.approval,
    // Laporan Grok §6: izin adalah bagian antrian Kerja harian — tab
    // primer di mobile dengan badge, bukan menumpang di More.
    primaryOnMobile: true,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.surfaces,
    'Interactive UI',
    TikoGlyph.web,
    primaryOnMobile: false,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.sessions,
    'Chat history',
    TikoGlyph.chat,
    primaryOnMobile: false,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.tasks,
    'Tasks',
    TikoGlyph.task,
    primaryOnMobile: false,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.skills,
    'Skills',
    TikoGlyph.skill,
    primaryOnMobile: false,
    section: 'Knowledge',
  ),
  AppRouteInfo(
    AppRoute.lessons,
    'Lessons',
    TikoGlyph.info,
    primaryOnMobile: false,
    section: 'Knowledge',
  ),
  AppRouteInfo(
    AppRoute.training,
    'AI training',
    TikoGlyph.model,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.bots,
    'Bots',
    TikoGlyph.agent,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.teams,
    'Bot teams',
    TikoGlyph.team,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.swarm,
    'Swarm board',
    TikoGlyph.workflow,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.mcpMarketplace,
    'MCP marketplace',
    TikoGlyph.integrations,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.research,
    'Research',
    TikoGlyph.research,
    primaryOnMobile: false,
    section: 'Knowledge',
  ),
  AppRouteInfo(
    AppRoute.providers,
    'Models & providers',
    TikoGlyph.provider,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.plugins,
    'Extensions',
    TikoGlyph.tool,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.channels,
    'Messaging channels',
    TikoGlyph.channels,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.smartHome,
    'Smart home',
    TikoGlyph.home,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.automations,
    'Automations',
    TikoGlyph.schedule,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.security,
    'Security',
    TikoGlyph.security,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.audit,
    'Security activity',
    TikoGlyph.logs,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.governance,
    'AI governance',
    TikoGlyph.governance,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.deviceAuth,
    'Device authentication',
    TikoGlyph.security,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.artifacts,
    'Files & outputs',
    TikoGlyph.file,
    primaryOnMobile: false,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.runs,
    'Activity',
    TikoGlyph.activity,
    primaryOnMobile: true,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.mission,
    'Team runs',
    TikoGlyph.channels,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.missionBoard,
    'Mission board',
    TikoGlyph.task,
    primaryOnMobile: false,
    section: 'Agents',
  ),
  AppRouteInfo(
    AppRoute.memory,
    'Memory',
    TikoGlyph.memory,
    primaryOnMobile: false,
    section: 'Knowledge',
  ),
  AppRouteInfo(
    AppRoute.events,
    'Events',
    TikoGlyph.events,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.logs,
    'Logs',
    TikoGlyph.logs,
    primaryOnMobile: false,
    section: 'Control',
  ),
  AppRouteInfo(
    AppRoute.hooks,
    'Event rules',
    TikoGlyph.workflow,
    primaryOnMobile: false,
    section: 'Settings',
  ),
  AppRouteInfo(
    AppRoute.toolHooks,
    'Tool hooks',
    TikoGlyph.tool,
    primaryOnMobile: false,
    section: 'Settings',
  ),
  AppRouteInfo(
    AppRoute.agentConfig,
    'Agent algorithm',
    TikoGlyph.settings,
    primaryOnMobile: false,
    section: 'Settings',
  ),
  AppRouteInfo(
    AppRoute.integrations,
    'Integrations',
    TikoGlyph.integrations,
    primaryOnMobile: false,
    section: 'Connections',
  ),
  AppRouteInfo(
    AppRoute.listingDraft,
    'Listing drafts',
    TikoGlyph.integrations,
    primaryOnMobile: false,
    section: 'Workspace',
  ),
  AppRouteInfo(
    AppRoute.settings,
    'Settings',
    TikoGlyph.settings,
    primaryOnMobile: false,
    section: 'Settings',
  ),
];

const String kMobileMoreLabel = 'More';

/// GUI-P2-01: Simple mode keeps the everyday control center (chat, workspace,
/// activity, approval, history, tasks, memory, settings); modul teknis
/// (skills, bots, providers, tools/MCP/plugins, channels, automation,
/// security, audit, artifacts, team runs, events, logs, graf/editor) hanya
/// muncul pada Advanced mode. Kemampuan runtime tidak berubah — ini murni
/// progressive disclosure di layer navigasi.
const Set<AppRoute> kSimpleRoutes = {
  AppRoute.chat,
  AppRoute.dashboard,
  AppRoute.runs,
  AppRoute.approvals,
  AppRoute.sessions,
  AppRoute.tasks,
  AppRoute.memory,
  AppRoute.settings,
};

/// Route map yang terlihat sesuai mode: [advanced] = false hanya
/// menyisakan [kSimpleRoutes] dalam urutan [kAppRoutes].
List<AppRouteInfo> visibleRoutes({required bool advanced}) => advanced
    ? kAppRoutes
    : kAppRoutes.where((entry) => kSimpleRoutes.contains(entry.route)).toList();

extension AppRoutePresentation on AppRoute {
  AppRouteInfo get info =>
      kAppRoutes.firstWhere((entry) => entry.route == this);

  String get label => info.label;
  TikoGlyph get icon => info.icon;
  bool get primaryOnMobile => info.primaryOnMobile;
}

/// Primary destinations in mobile bottom-bar order, followed by the More
/// entry that groups the remaining routes.
List<AppRouteInfo> get kMobilePrimaryRoutes =>
    kAppRoutes.where((entry) => entry.primaryOnMobile).toList();

/// Variant yang menghormati mode Simple/Advanced (GUI-P2-01) — shell mobile
/// memakai ini agar bottom bar selalu konsisten dengan daftar route aktif.
List<AppRouteInfo> mobilePrimaryRoutes(List<AppRouteInfo> entries) =>
    entries.where((entry) => entry.primaryOnMobile).toList();
