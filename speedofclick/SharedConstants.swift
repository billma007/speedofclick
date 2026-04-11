import Foundation

public enum L10n {
    public static let overrideKey = "speedofclick.language.override"

    public enum AppLanguage: String, CaseIterable, Identifiable {
        case system
        case zh
        case en
        case fr

        public var id: String { rawValue }

        public var titleKey: String {
            switch self {
            case .system: return "menu.language.system"
            case .zh: return "menu.language.zh"
            case .en: return "menu.language.en"
            case .fr: return "menu.language.fr"
            }
        }
    }

    public static func persistLanguageOverride(_ rawValue: String) {
        UserDefaults.standard.set(rawValue, forKey: overrideKey)
        UserDefaults(suiteName: SharedConstants.appGroupIdentifier)?.set(rawValue, forKey: overrideKey)
    }

    private static func normalizedLanguageCode(_ raw: String) -> String? {
        let value = raw.lowercased()
        if value == AppLanguage.zh.rawValue || value.hasPrefix("zh-hans") || value.hasPrefix("zh-hant") || value.hasPrefix("zh") {
            return "zh"
        }
        if value == AppLanguage.fr.rawValue || value.hasPrefix("fr") {
            return "fr"
        }
        if value == AppLanguage.en.rawValue || value.hasPrefix("en") {
            return "en"
        }
        return nil
    }

    private static func languageCode() -> String {
        if let overrideRaw = UserDefaults.standard.string(forKey: overrideKey),
           overrideRaw != AppLanguage.system.rawValue,
           let mapped = normalizedLanguageCode(overrideRaw) {
            return mapped
        }

        let preferred = Locale.preferredLanguages.first?.lowercased() ?? Locale.current.identifier.lowercased()
        if preferred.hasPrefix("zh-hans") || preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh") {
            return "zh"
        }
        if preferred.hasPrefix("fr") { return "fr" }
        return "en"
    }

    private static let zh: [String: String] = [
        "app.title": "Speed of Click",
        "sidebar.dashboard": "实时分析",
        "sidebar.analysis": "历史连击",
        "sidebar.widget_settings": "软件设置",
        "sidebar.about": "关于软件",
        "sidebar.select_mode": "请选择一个模式",

        "widget.settings.title": "桌面小组件刷新与显示策略",
        "widget.settings.description": "为了省电，macOS 会限制桌面小组件的最高刷新频率（通常只能几分钟刷新一次）。因此，小组件更适合用来统览长期的宏观数据，而不是闪烁跳动的秒级数据。",
        "widget.settings.range_title": "选择小组件显示范围和单位",
        "widget.settings.time_span": "时间跨度",
        "widget.settings.data_management": "数据管理",
        "widget.settings.software_updates": "软件更新",
        "widget.settings.clear_data": "清空数据",
        "widget.settings.export_data": "导出数据",
        "widget.settings.import_data": "导入数据",
        "widget.settings.default_hint": "可将日志清空或导出为 JSON，并可再次导入恢复。",
        "widget.settings.clear_success": "已清空本地数据。",
        "widget.settings.clear_failed": "清空失败：%@",
        "widget.settings.clear_confirm_title": "确认清空数据",
        "widget.settings.clear_confirm_message": "此操作会删除本地全部统计数据且不可恢复，是否继续？",
        "widget.settings.clear_confirm_action": "确认清空",
        "widget.settings.export_success": "导出成功：%@",
        "widget.settings.export_failed": "导出失败：%@",
        "widget.settings.import_success": "导入成功：%d 个数据文件。",
        "widget.settings.import_failed": "导入失败：%@",
        "widget.settings.check_updates": "检查更新",
        "widget.settings.checking_updates": "检查中...",
        "widget.settings.up_to_date": "当前已是最新版本（%@）。",
        "widget.settings.update_available_title": "发现新版本",
        "widget.settings.update_available_message": "检测到新版本 %@，是否前往 Release 页面下载更新？",
        "widget.settings.go_to_release": "前往更新",
        "widget.settings.update_opened": "已打开 Release 页面。",
        "widget.settings.update_check_failed": "检查更新失败：%@",
        "widget.settings.version": "版本 %@（构建 %@）",

        "dashboard.realtime_speed": "实时速度",
        "dashboard.count_per_window": "%@ / %@",
        "dashboard.time_range": "时间范围",
        "dashboard.chart_type": "图表类型",
        "dashboard.avg_label": "均值 %d",
        "dashboard.top_keys_title": "该间隔内按键 Top 3",
        "dashboard.top_key_line": "%d. %@：%d 次（%.1f%%）",
        "dashboard.top_key_placeholder": "%d. --",
        "dashboard.key_others": "其他",
        "dashboard.back_to_now": "回到现在",
        "dashboard.auto_start": "开机自启动",
        "common.quit": "退出",

        "analysis.daily_title": "按日统计敲击数",
        "analysis.weekly_title": "每周汇总数",
        "analysis.mode": "视图模式",
        "analysis.day": "日",
        "analysis.week": "周",
        "analysis.avg": "平均: %d %@",
        "analysis.no_data": "暂无数据",
        "analysis.avg_label": "均值 %d",
        "analysis.today": "今天",
        "analysis.hour_suffix": "%d时",

        "menu.open_panel": "打开主面板",
        "menu.quit": "退出 Speed of Click",
        "menu.language": "Language",
        "menu.language.system": "跟随系统",
        "menu.language.zh": "中文",
        "menu.language.en": "English",
        "menu.language.fr": "Francais",
        "menu.help.open": "Speed of Click 帮助",
        "help.title": "Speed of Click 帮助",
        "help.ok": "我知道了",
        "help.body": "1. 首次使用请先授予辅助功能权限，应用才可统计全局键盘输入。\n2. 实时分析页可切换时间范围与图表类型，查看当前输入强度。\n3. 历史连击页支持按日/按周查看，帮助识别你的输入习惯。\n4. 软件设置页可设置小组件统计跨度，并支持清空、导出、导入 JSON 数据。\n5. 顶部菜单 Language 可手动切换语言；选择跟随系统时：简中/繁中为中文，法语为法语，其它为英语。",

        "permissions.title": "Speed of Click 需要系统权限",
        "permissions.description": "为了能够在后台静默无感地统计您的键盘敲击速度，应用需要获取\n“辅助功能”(Accessibility) 权限。",
        "permissions.open_settings": "打开系统设置授权",
        "permissions.waiting": "等待授权...",

        "timewindow.sec10": "10秒",
        "timewindow.sec30": "30秒",
        "timewindow.min1": "1分钟",
        "timewindow.min5": "5分钟",
        "timewindow.min10": "10分钟",
        "timewindow.min30": "30分钟",
        "timewindow.hour1": "1小时",

        "chart.line": "曲线图",
        "chart.bar": "柱状图",

        "widget.window.1h": "过去 1 小时内",
        "widget.window.3h": "过去 3 小时内",
        "widget.window.12h": "过去 12 小时内",
        "widget.display_name": "极速测键 历史",
        "widget.description": "在桌面上展示宏观的键盘使用情况。",
        "widget.average": "均值 %d",

        "widget.span.1h": "1小时内每5分钟数据",
        "widget.span.3h": "3小时内每15分钟数据",
        "widget.span.12h": "12小时内每1小时数据",

        "about.description": "Speed of Click 用于统计全局键盘敲击频率，提供实时趋势、历史汇总与桌面小组件展示，帮助你持续观察输入节奏。",
        "about.version": "版本 %@（构建 %@）",
        "about.github_project": "打开 GitHub 项目页面",
        "about.author_title": "关于作者",
        "about.author_name": "BillMa007",
        "about.author_github": "GitHub 主页: https://github.com/billma007",
        "about.author_website": "个人主页: https://billma.top",
        "about.ai_notice": "声明：本程序含有用 AI 生成的代码。",
        "about.license_notice": "开源协议：",
        "about.license_name": "GNU LGPL 3.0",
        "about.changelog_button": "更新日志",
        "about.changelog_title": "更新日志",
        "about.changelog.1_1_3": "1.1.3\n\n- 实时分析新增柱条双击查看：双击任一柱条可切换为该时段统计数据。\n- 新增“回到现在”按钮，且双击最后一根柱条可快速恢复实时数据。\n- 小组件数据读取增加日志回退机制，避免偶发共享文件失效时出现空数据。",
        "about.changelog.1_1_2": "1.1.2\n\n- 新增 GNU LGPL 3.0 协议声明，并在关于页提供协议全文查看入口。\n- 优化软件设置布局，支持滚动浏览，避免窄窗口下操作按钮被遮挡。\n- 关于软件页新增“更新日志”按钮，可在应用内查看版本变更。",

        "common.times_unit": "次",
        "common.cancel": "取消",
        "common.cancelled": "用户取消了操作"
    ]

    private static let en: [String: String] = [
        "app.title": "Speed of Click",
        "sidebar.dashboard": "Realtime Analysis",
        "sidebar.analysis": "History",
        "sidebar.widget_settings": "Software Settings",
        "sidebar.about": "About",
        "sidebar.select_mode": "Please select a mode",

        "widget.settings.title": "Desktop Widget Refresh & Display Policy",
        "widget.settings.description": "To save power, macOS limits widget refresh frequency (usually every few minutes). Widgets are better for long-term overview data rather than second-level real-time updates.",
        "widget.settings.range_title": "Choose widget display range and unit",
        "widget.settings.time_span": "Time Span",
        "widget.settings.data_management": "Data Management",
        "widget.settings.software_updates": "Software Updates",
        "widget.settings.clear_data": "Clear Data",
        "widget.settings.export_data": "Export Data",
        "widget.settings.import_data": "Import Data",
        "widget.settings.default_hint": "You can clear logs, export to JSON, and import later to restore.",
        "widget.settings.clear_success": "Local data cleared.",
        "widget.settings.clear_failed": "Clear failed: %@",
        "widget.settings.clear_confirm_title": "Confirm Data Deletion",
        "widget.settings.clear_confirm_message": "This will permanently delete all local statistics and cannot be undone. Continue?",
        "widget.settings.clear_confirm_action": "Delete All Data",
        "widget.settings.export_success": "Exported: %@",
        "widget.settings.export_failed": "Export failed: %@",
        "widget.settings.import_success": "Imported successfully: %d files.",
        "widget.settings.import_failed": "Import failed: %@",
        "widget.settings.check_updates": "Check for Updates",
        "widget.settings.checking_updates": "Checking...",
        "widget.settings.up_to_date": "You are on the latest version (%@).",
        "widget.settings.update_available_title": "Update Available",
        "widget.settings.update_available_message": "A newer version %@ is available. Open Releases to update now?",
        "widget.settings.go_to_release": "Open Releases",
        "widget.settings.update_opened": "Releases page opened.",
        "widget.settings.update_check_failed": "Update check failed: %@",
        "widget.settings.version": "Version %@ (Build %@)",

        "dashboard.realtime_speed": "Realtime Speed",
        "dashboard.count_per_window": "%@ / %@",
        "dashboard.time_range": "Time Range",
        "dashboard.chart_type": "Chart Type",
        "dashboard.avg_label": "Avg %d",
        "dashboard.top_keys_title": "Top 3 Keys In This Interval",
        "dashboard.top_key_line": "%d. %@: %d (%.1f%%)",
        "dashboard.top_key_placeholder": "%d. --",
        "dashboard.key_others": "Others",
        "dashboard.back_to_now": "Back To Now",
        "dashboard.auto_start": "Launch at Login",
        "common.quit": "Quit",

        "analysis.daily_title": "Daily Keystrokes",
        "analysis.weekly_title": "Weekly Summary",
        "analysis.mode": "View Mode",
        "analysis.day": "Day",
        "analysis.week": "Week",
        "analysis.avg": "Average: %d %@",
        "analysis.no_data": "No data",
        "analysis.avg_label": "Avg %d",
        "analysis.today": "Today",
        "analysis.hour_suffix": "%dh",

        "menu.open_panel": "Open Main Panel",
        "menu.quit": "Quit Speed of Click",
        "menu.language": "Language",
        "menu.language.system": "Follow System",
        "menu.language.zh": "Chinese",
        "menu.language.en": "English",
        "menu.language.fr": "French",
        "menu.help.open": "Speed of Click Help",
        "help.title": "Speed of Click Help",
        "help.ok": "OK",
        "help.body": "1. Grant Accessibility permission on first launch so the app can count global keystrokes.\n2. In Realtime Analysis, switch time range and chart type to view current typing intensity.\n3. In History, use daily/weekly mode to review your typing patterns.\n4. In Software Settings, choose widget stats span and clear/export/import JSON data.\n5. Use the Language menu in the top bar to switch language manually. In System mode: Simplified/Traditional Chinese -> Chinese, French -> French, otherwise English.",

        "permissions.title": "Speed of Click needs system permission",
        "permissions.description": "To silently track your keystroke speed in the background, the app needs Accessibility permission.",
        "permissions.open_settings": "Open System Settings",
        "permissions.waiting": "Waiting for permission...",

        "timewindow.sec10": "10s",
        "timewindow.sec30": "30s",
        "timewindow.min1": "1m",
        "timewindow.min5": "5m",
        "timewindow.min10": "10m",
        "timewindow.min30": "30m",
        "timewindow.hour1": "1h",

        "chart.line": "Line",
        "chart.bar": "Bar",

        "widget.window.1h": "Past 1 hour",
        "widget.window.3h": "Past 3 hours",
        "widget.window.12h": "Past 12 hours",
        "widget.display_name": "Speed of Click History",
        "widget.description": "Show macro keyboard usage on desktop.",
        "widget.average": "Avg %d",

        "widget.span.1h": "1 hour, data every 5 minutes",
        "widget.span.3h": "3 hours, data every 15 minutes",
        "widget.span.12h": "12 hours, data every 1 hour",

        "about.description": "Speed of Click tracks global keyboard activity and presents realtime trends, historical summaries, and widget snapshots to help you understand your typing rhythm.",
        "about.version": "Version %@ (Build %@)",
        "about.github_project": "Open GitHub Project",
        "about.author_title": "Author",
        "about.author_name": "BillMa007",
        "about.author_github": "GitHub: https://github.com/billma007",
        "about.author_website": "Website: https://billma.top",
        "about.ai_notice": "Notice: This application contains code generated with AI.",
        "about.license_notice": "Open-source license:",
        "about.license_name": "GNU LGPL 3.0",
        "about.changelog_button": "Changelog",
        "about.changelog_title": "Changelog",
        "about.changelog.1_1_3": "1.1.3\n\n- Added bar double-click inspection in Realtime Analysis to view metrics for the selected bucket interval.\n- Added a Back To Now action, and double-clicking the latest bar now restores realtime mode.\n- Added widget data fallback from shared log files to prevent occasional empty data states.",
        "about.changelog.1_1_2": "1.1.2\n\n- Added a GNU LGPL 3.0 license declaration with an in-app link to the full license text.\n- Improved Software Settings layout to support scrolling so controls are not clipped in narrow windows.\n- Added a Changelog button in About to view version updates inside the app.",

        "common.times_unit": "hits",
        "common.cancel": "Cancel",
        "common.cancelled": "Operation cancelled"
    ]

    private static let fr: [String: String] = [
        "app.title": "Speed of Click",
        "sidebar.dashboard": "Analyse en temps reel",
        "sidebar.analysis": "Historique",
        "sidebar.widget_settings": "Parametres logiciel",
        "sidebar.about": "A propos",
        "sidebar.select_mode": "Veuillez selectionner un mode",

        "widget.settings.title": "Politique d'actualisation et d'affichage du widget",
        "widget.settings.description": "Pour economiser l'energie, macOS limite la frequence d'actualisation des widgets. Les widgets conviennent mieux a une vue d'ensemble long terme qu'a des mises a jour seconde par seconde.",
        "widget.settings.range_title": "Choisir la plage d'affichage et l'unite du widget",
        "widget.settings.time_span": "Plage temporelle",
        "widget.settings.data_management": "Gestion des donnees",
        "widget.settings.software_updates": "Mises a jour logiciel",
        "widget.settings.clear_data": "Effacer les donnees",
        "widget.settings.export_data": "Exporter les donnees",
        "widget.settings.import_data": "Importer les donnees",
        "widget.settings.default_hint": "Vous pouvez effacer les journaux, exporter en JSON puis reimporter plus tard.",
        "widget.settings.clear_success": "Donnees locales effacees.",
        "widget.settings.clear_failed": "Echec de l'effacement : %@",
        "widget.settings.clear_confirm_title": "Confirmer la suppression des donnees",
        "widget.settings.clear_confirm_message": "Cette action supprimera definitivement toutes les statistiques locales et ne peut pas etre annulee. Continuer ?",
        "widget.settings.clear_confirm_action": "Tout supprimer",
        "widget.settings.export_success": "Export reussi : %@",
        "widget.settings.export_failed": "Echec de l'export : %@",
        "widget.settings.import_success": "Import reussi : %d fichiers.",
        "widget.settings.import_failed": "Echec de l'import : %@",
        "widget.settings.check_updates": "Verifier les mises a jour",
        "widget.settings.checking_updates": "Verification...",
        "widget.settings.up_to_date": "Vous utilisez deja la derniere version (%@).",
        "widget.settings.update_available_title": "Mise a jour disponible",
        "widget.settings.update_available_message": "Une nouvelle version %@ est disponible. Ouvrir la page Releases pour mettre a jour ?",
        "widget.settings.go_to_release": "Ouvrir Releases",
        "widget.settings.update_opened": "Page Releases ouverte.",
        "widget.settings.update_check_failed": "Echec de la verification : %@",
        "widget.settings.version": "Version %@ (Build %@)",

        "dashboard.realtime_speed": "Vitesse en temps reel",
        "dashboard.count_per_window": "%@ / %@",
        "dashboard.time_range": "Plage",
        "dashboard.chart_type": "Type de graphique",
        "dashboard.avg_label": "Moy %d",
        "dashboard.top_keys_title": "Top 3 des touches sur cet intervalle",
        "dashboard.top_key_line": "%d. %@ : %d (%.1f%%)",
        "dashboard.top_key_placeholder": "%d. --",
        "dashboard.key_others": "Autres",
        "dashboard.back_to_now": "Retour au direct",
        "dashboard.auto_start": "Demarrer a la connexion",
        "common.quit": "Quitter",

        "analysis.daily_title": "Frappes quotidiennes",
        "analysis.weekly_title": "Resume hebdomadaire",
        "analysis.mode": "Mode d'affichage",
        "analysis.day": "Jour",
        "analysis.week": "Semaine",
        "analysis.avg": "Moyenne : %d %@",
        "analysis.no_data": "Aucune donnee",
        "analysis.avg_label": "Moy %d",
        "analysis.today": "Aujourd'hui",
        "analysis.hour_suffix": "%dh",

        "menu.open_panel": "Ouvrir le panneau principal",
        "menu.quit": "Quitter Speed of Click",
        "menu.language": "Language",
        "menu.language.system": "Suivre le systeme",
        "menu.language.zh": "Chinois",
        "menu.language.en": "Anglais",
        "menu.language.fr": "Francais",
        "menu.help.open": "Aide Speed of Click",
        "help.title": "Aide Speed of Click",
        "help.ok": "OK",
        "help.body": "1. Accordez l'autorisation Accessibilite au premier lancement pour compter les frappes globales.\n2. Dans l'analyse en temps reel, changez la plage et le type de graphique pour voir l'intensite actuelle.\n3. Dans l'historique, utilisez le mode jour/semaine pour observer vos habitudes de frappe.\n4. Dans les parametres logiciel, choisissez la plage de stats du widget et effacez/exportez/importez les donnees JSON.\n5. Utilisez le menu Language en haut pour changer la langue manuellement. En mode systeme : chinois simplifie/traditionnel -> chinois, francais -> francais, sinon anglais.",

        "permissions.title": "Speed of Click requiert une autorisation systeme",
        "permissions.description": "Pour suivre discretement votre vitesse de frappe en arriere-plan, l'application a besoin de l'autorisation Accessibilite.",
        "permissions.open_settings": "Ouvrir les reglages systeme",
        "permissions.waiting": "En attente de l'autorisation...",

        "timewindow.sec10": "10s",
        "timewindow.sec30": "30s",
        "timewindow.min1": "1min",
        "timewindow.min5": "5min",
        "timewindow.min10": "10min",
        "timewindow.min30": "30min",
        "timewindow.hour1": "1h",

        "chart.line": "Courbe",
        "chart.bar": "Barres",

        "widget.window.1h": "Derniere heure",
        "widget.window.3h": "Dernieres 3 heures",
        "widget.window.12h": "Dernieres 12 heures",
        "widget.display_name": "Historique Speed of Click",
        "widget.description": "Afficher l'usage clavier global sur le bureau.",
        "widget.average": "Moy %d",

        "widget.span.1h": "1 heure, donnees toutes les 5 minutes",
        "widget.span.3h": "3 heures, donnees toutes les 15 minutes",
        "widget.span.12h": "12 heures, donnees toutes les 1 heure",

        "about.description": "Speed of Click suit l'activite clavier globale et affiche les tendances en temps reel, les resumes historiques et les donnees widget pour mieux comprendre votre rythme de frappe.",
        "about.version": "Version %@ (Build %@)",
        "about.github_project": "Ouvrir le projet GitHub",
        "about.author_title": "Auteur",
        "about.author_name": "BillMa007",
        "about.author_github": "GitHub : https://github.com/billma007",
        "about.author_website": "Site personnel : https://billma.top",
        "about.ai_notice": "Declaration : cette application contient du code genere avec l'IA.",
        "about.license_notice": "Licence open source :",
        "about.license_name": "GNU LGPL 3.0",
        "about.changelog_button": "Journal des modifications",
        "about.changelog_title": "Journal des modifications",
        "about.changelog.1_1_3": "1.1.3\n\n- Ajout de l'inspection par double-clic des barres dans l'analyse temps reel pour afficher les statistiques de l'intervalle selectionne.\n- Ajout de l'action Retour au direct, et le double-clic sur la derniere barre restaure le mode temps reel.\n- Ajout d'un mecanisme de secours depuis les journaux partages pour eviter les etats de widget sans donnees.",
        "about.changelog.1_1_2": "1.1.2\n\n- Ajout d'une declaration de licence GNU LGPL 3.0 avec un acces direct au texte complet dans l'application.\n- Amelioration de la mise en page des Parametres logiciel avec defilement pour eviter les controles coupes dans les fenetres etroites.\n- Ajout d'un bouton Journal des modifications dans A propos pour consulter les changements de version.",

        "common.times_unit": "frappes",
        "common.cancel": "Annuler",
        "common.cancelled": "Operation annulee"
    ]

    public static func text(_ key: String) -> String {
        let lang = languageCode()
        switch lang {
        case "fr":
            return fr[key] ?? en[key] ?? key
        case "en":
            return en[key] ?? zh[key] ?? key
        default:
            return zh[key] ?? en[key] ?? key
        }
    }

    public static func format(_ key: String, _ args: CVarArg...) -> String {
        let formatString = text(key)
        return String(format: formatString, locale: Locale.current, arguments: args)
    }
}

public enum WidgetTimeWindow: Int, CaseIterable, Identifiable {
    case oneHour = 1
    case threeHours = 3
    case twelveHours = 12
    
    public var id: Int { rawValue }
    
    public var title: String {
        switch self {
        case .oneHour: return L10n.text("widget.span.1h")
        case .threeHours: return L10n.text("widget.span.3h")
        case .twelveHours: return L10n.text("widget.span.12h")
        }
    }
    
    public var totalTimeInterval: TimeInterval {
        return TimeInterval(rawValue * 3600)
    }
    
    public var stepInterval: TimeInterval {
        switch self {
        case .oneHour: return 300
        case .threeHours: return 900
        case .twelveHours: return 3600
        }
    }
}

/// Shared keys used across the main app and widget extension.
public struct SharedConstants {
    /// App Group used to share files and defaults between targets.
    public static let appGroupIdentifier = "group.com.billma.speedofclick.shared"
    public static let historyDataKey = "speedofclick_historical_data"
    public static let widgetTimeWindowKey = "speedofclick_widget_window"
}

