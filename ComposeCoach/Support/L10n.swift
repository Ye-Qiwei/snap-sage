import Foundation

/// In-app language, switchable in Settings (default Chinese).
enum AppLanguage: String, CaseIterable, Identifiable {
    case zh, ja, en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zh: return "中文"
        case .ja: return "日本語"
        case .en: return "English"
        }
    }
}

/// Every piece of text the app shows. Suggestions carry a key, so the language can change at any time.
enum L10nKey: String {
    // Suggestions
    case horizonRotateCCW, horizonRotateCW
    case headCutAimUp, headCutStepBack, headroomTooMuch
    case faceCutLeft, faceCutRight
    case feetCut, ankleAtEdge, kneeAtEdge
    case handCutLeft, handCutRight
    case backlitFace, splitLightTurnLeft, splitLightTurnRight
    case overexposed, underexposed
    case readyToShoot
    // UI
    case settings, language, showGrid, showDetections, clearLog, logCleared
    case imageCheck, pickPhoto, imageCheckHint, noIssues, facesDetected, tiltLabel
    case cameraDenied, openSettings, meter, savedToPhotos, saveFailed
    case analyzing, version, close, displaySection, dataSection, toolsSection
    case cameraFailed, suggestionsFound
    // Stage 2: scene rules
    case verticalsConverge, almostTopDown, ultrawideFood
    case petCutLeft, petCutRight, petCutTop, petCutBottom, petLookDown, petSmall
    case ultrawideClose, ultrawideEdge, fullBodyLookDown, cloudSuggestion
    // Stage 2: scenes
    case sceneAuto, sceneAutoNow, scenePortrait, scenePeopleScenery, sceneLandscape, sceneArchitecture
    case sceneFood, scenePet, sceneDetected
    // Stage 2: cloud
    case cloudOff, cloudNoKey, cloudOffline, cloudOverBudget, cloudWaiting, cloudThinking, cloudReady
    case cloudFailed, cloudKeyInvalid, askAgain, compositionGood, switchToZoom, staleHint, scoreLabel
    case comparePick, comparePending, switchCamera, tipCounter
    case cloudSection, cloudSettings, cloudEnabled, cloudHint, providerLabel, claudeModelLabel
    case compareMode, compareHint, apiKeyFor, keySaved, keyNotSet, keyPlaceholder, save, delete, getKey
    case keyNote, testConnection, testOK, testFailed, testing, budgetLabel, usageSection, usageLine
    case usageTotal, resetUsage, cardsLoaded, askCloudPhoto, cloudResults, noKeyForCheck
    // Stage 2: model choice and evaluation
    case primaryModel, compareModelLabel, modelsHint, refreshModels, modelsUpdated, modelsNeverUpdated
    case modelsRefreshing, modelsRefreshFailed, noKeyShort, priceExact, priceEstimated, priceUnknown, imageUnknown
    case evaluationTitle, verdictLabel, strengthsLabel, dimsLabel, problemsLabel, tapForDetails
    case dimSubject, dimPlacement, dimEdges, dimBackground, dimLight, dimLines, dimDepth, noEvaluationYet
    case shotHistory, shotHistoryHint, noShots, clearShots, adviceStale, localOnlyShot, localRulesLabel, localFallback
    case readyWithScore, readyPlateau, scoreTarget, goodScoreLabel, goodScoreHint
}

enum L10n {
    static func text(_ key: L10nKey, _ language: AppLanguage, _ args: [String] = []) -> String {
        let template: String
        if let extra = L10nStage2.text(key, language) {
            template = extra
        } else {
            switch language {
            case .zh: template = zh(key)
            case .ja: template = ja(key)
            case .en: template = en(key)
            }
        }
        guard !args.isEmpty else { return template }
        return String(format: template, arguments: args.map { $0 as CVarArg })
    }

    private static func zh(_ key: L10nKey) -> String {
        switch key {
        case .horizonRotateCCW: return "画面歪了 %@°，逆时针转一点"
        case .horizonRotateCW: return "画面歪了 %@°，顺时针转一点"
        case .headCutAimUp: return "头顶被切掉了，镜头稍微往上抬"
        case .headCutStepBack: return "头顶被切掉了，后退一步"
        case .headroomTooMuch: return "头顶上方空太多，镜头往下压一点"
        case .faceCutLeft: return "画面左边的人被切到了，镜头往左移一点"
        case .faceCutRight: return "画面右边的人被切到了，镜头往右移一点"
        case .feetCut: return "脚被切掉了，后退一步把脚拍全"
        case .ankleAtEdge: return "底边正好切在脚踝上，后退半步把脚拍全"
        case .kneeAtEdge: return "底边切在膝盖上，后退一步把小腿拍进来"
        case .handCutLeft: return "左边的手被切到了，镜头往左移一点"
        case .handCutRight: return "右边的手被切到了，镜头往右移一点"
        case .backlitFace: return "脸太暗（逆光），点一下脸测光"
        case .splitLightTurnLeft: return "半边脸在阴影里，请对方把脸朝画面左边（亮的一侧）转一点"
        case .splitLightTurnRight: return "半边脸在阴影里，请对方把脸朝画面右边（亮的一侧）转一点"
        case .overexposed: return "亮部过曝了，点一下画面最亮的地方测光"
        case .underexposed: return "画面太暗，点一下想看清的地方测光"
        case .readyToShoot: return "可以拍了"
        case .settings: return "设置"
        case .language: return "语言"
        case .showGrid: return "显示三分线"
        case .showDetections: return "显示检测框（调试）"
        case .clearLog: return "清空使用记录"
        case .logCleared: return "使用记录已清空"
        case .imageCheck: return "用照片检查规则"
        case .pickPhoto: return "选一张照片"
        case .imageCheckHint: return "从相册选一张照片，用和取景时相同的规则检查它。"
        case .noIssues: return "没有发现问题"
        case .facesDetected: return "%@ 张人脸"
        case .tiltLabel: return "倾斜 %@°"
        case .cameraDenied: return "需要相机权限才能取景。请在系统设置里允许「构图助手」使用相机。"
        case .openSettings: return "打开系统设置"
        case .meter: return "测光"
        case .savedToPhotos: return "已存入相册"
        case .saveFailed: return "保存失败，请检查相册权限"
        case .analyzing: return "正在分析…"
        case .version: return "版本"
        case .close: return "关闭"
        case .displaySection: return "显示"
        case .dataSection: return "数据"
        case .toolsSection: return "工具"
        case .cameraFailed: return "相机启动失败"
        case .suggestionsFound: return "发现 %@ 条建议"
        default: return key.rawValue
        }
    }

    private static func ja(_ key: L10nKey) -> String {
        switch key {
        case .horizonRotateCCW: return "画面が %@° 傾いています。反時計回りに少し回して"
        case .horizonRotateCW: return "画面が %@° 傾いています。時計回りに少し回して"
        case .headCutAimUp: return "頭が切れています。カメラを少し上に向けて"
        case .headCutStepBack: return "頭が切れています。一歩下がって"
        case .headroomTooMuch: return "頭の上の空きが多すぎます。カメラを少し下に向けて"
        case .faceCutLeft: return "左端の人が切れています。カメラを少し左へ"
        case .faceCutRight: return "右端の人が切れています。カメラを少し右へ"
        case .feetCut: return "足が切れています。一歩下がって足まで入れて"
        case .ankleAtEdge: return "下端が足首で切れています。半歩下がって足まで入れて"
        case .kneeAtEdge: return "下端が膝で切れています。一歩下がってすねまで入れて"
        case .handCutLeft: return "左の手が切れています。カメラを少し左へ"
        case .handCutRight: return "右の手が切れています。カメラを少し右へ"
        case .backlitFace: return "顔が暗い（逆光）。顔をタップして測光"
        case .splitLightTurnLeft: return "顔の半分が影です。画面の左（明るい側）へ顔を少し向けてもらって"
        case .splitLightTurnRight: return "顔の半分が影です。画面の右（明るい側）へ顔を少し向けてもらって"
        case .overexposed: return "白飛びしています。一番明るい所をタップして測光"
        case .underexposed: return "画面が暗すぎます。見せたい所をタップして測光"
        case .readyToShoot: return "撮影OK"
        case .settings: return "設定"
        case .language: return "言語"
        case .showGrid: return "三分割グリッドを表示"
        case .showDetections: return "検出枠を表示（デバッグ）"
        case .clearLog: return "使用記録を消去"
        case .logCleared: return "使用記録を消去しました"
        case .imageCheck: return "写真でルールを確認"
        case .pickPhoto: return "写真を選ぶ"
        case .imageCheckHint: return "写真を1枚選ぶと、撮影時と同じルールでチェックします。"
        case .noIssues: return "問題は見つかりませんでした"
        case .facesDetected: return "顔 %@ 件"
        case .tiltLabel: return "傾き %@°"
        case .cameraDenied: return "カメラへのアクセスが必要です。設定で「構図助手」のカメラを許可してください。"
        case .openSettings: return "設定を開く"
        case .meter: return "測光"
        case .savedToPhotos: return "写真に保存しました"
        case .saveFailed: return "保存に失敗しました。写真へのアクセスを確認してください"
        case .analyzing: return "分析中…"
        case .version: return "バージョン"
        case .close: return "閉じる"
        case .displaySection: return "表示"
        case .dataSection: return "データ"
        case .toolsSection: return "ツール"
        case .cameraFailed: return "カメラを起動できませんでした"
        case .suggestionsFound: return "提案 %@ 件"
        default: return key.rawValue
        }
    }

    private static func en(_ key: L10nKey) -> String {
        switch key {
        case .horizonRotateCCW: return "Tilted %@°. Rotate slightly counterclockwise"
        case .horizonRotateCW: return "Tilted %@°. Rotate slightly clockwise"
        case .headCutAimUp: return "The head is cut off. Aim the camera up a little"
        case .headCutStepBack: return "The head is cut off. Take a step back"
        case .headroomTooMuch: return "Too much space above the head. Aim the camera down a little"
        case .faceCutLeft: return "The person on the left is cut off. Move the camera left"
        case .faceCutRight: return "The person on the right is cut off. Move the camera right"
        case .feetCut: return "The feet are cut off. Step back to include them"
        case .ankleAtEdge: return "The bottom edge cuts at the ankles. Step back a little"
        case .kneeAtEdge: return "The bottom edge cuts at the knees. Step back to include the shins"
        case .handCutLeft: return "A hand is cut off on the left. Move the camera left"
        case .handCutRight: return "A hand is cut off on the right. Move the camera right"
        case .backlitFace: return "The face is too dark (backlit). Tap the face to meter"
        case .splitLightTurnLeft: return "Half the face is in shadow. Ask them to turn toward the left of the frame (the bright side)"
        case .splitLightTurnRight: return "Half the face is in shadow. Ask them to turn toward the right of the frame (the bright side)"
        case .overexposed: return "Highlights are blown. Tap the brightest area to meter"
        case .underexposed: return "Too dark. Tap what you want to see to meter"
        case .readyToShoot: return "Good to shoot"
        case .settings: return "Settings"
        case .language: return "Language"
        case .showGrid: return "Show rule-of-thirds grid"
        case .showDetections: return "Show detection boxes (debug)"
        case .clearLog: return "Clear usage log"
        case .logCleared: return "Usage log cleared"
        case .imageCheck: return "Check rules on a photo"
        case .pickPhoto: return "Choose a photo"
        case .imageCheckHint: return "Pick a photo to check it with the same rules used while framing."
        case .noIssues: return "No issues found"
        case .facesDetected: return "%@ face(s)"
        case .tiltLabel: return "Tilt %@°"
        case .cameraDenied: return "Camera access is needed. Allow it for this app in Settings."
        case .openSettings: return "Open Settings"
        case .meter: return "Meter"
        case .savedToPhotos: return "Saved to Photos"
        case .saveFailed: return "Couldn't save. Check Photos access"
        case .analyzing: return "Analyzing…"
        case .version: return "Version"
        case .close: return "Close"
        case .displaySection: return "Display"
        case .dataSection: return "Data"
        case .toolsSection: return "Tools"
        case .cameraFailed: return "The camera failed to start"
        case .suggestionsFound: return "%@ suggestion(s)"
        default: return key.rawValue
        }
    }
}
