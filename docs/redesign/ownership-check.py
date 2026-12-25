"""Ownership check for BUILD-PLAN.md: phase 1, its wave D, phase 2, wave 2R and phase 3. Every file has at most one owner,
and in phase 2 none in scope has none. The trip-costs team's workers are TC1 to TC10 (BUILD-PLAN, "Two teams").
Run: python3 docs/redesign/ownership-check.py
"""
import subprocess, fnmatch, sys
import os; root=os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
files=subprocess.run(['git','-C',root,'ls-files','--cached','--others','--exclude-standard'],capture_output=True,text=True).stdout.split('\n')
files=[f for f in files if f]
S='Packages/Iter/Sources/'; T='Packages/Iter/Tests/'
def m(f,pat):
    if pat.endswith('/**'): return f.startswith(pat[:-2])
    if '*' in pat and '/' in f[len(pat.rsplit('/',1)[0])+1:] : return False
    return fnmatch.fnmatchcase(f,pat)
def check(name, owners, new, scope):
    allf=files+[n for n in new if n not in files]
    claim={}
    for o,(inc,exc) in owners.items():
        for f in allf:
            if any(m(f,p) for p in inc) and not any(m(f,p) for p in exc):
                claim.setdefault(f,[]).append(o)
    dbl={f:o for f,o in claim.items() if len(o)>1}
    print(f'== {name}: {len(claim)} files claimed; two owners: {len(dbl)}')
    for f,o in sorted(dbl.items())[:20]: print('   ',f,o)
    un=[f for f in allf if any(m(f,p) for p in scope) and f not in claim]
    print(f'   in scope with no owner: {len(un)}')
    for f in un[:40]: print('   ',f)
    miss=[n for n in new if n not in claim]
    print('   new files unclaimed:', miss)
p1={
 'M1':([S+'IterMap/Core/**',S+'IterMap/iOS/**',T+'IterMapTests/**',S+'IterFeatures/Map/**',T+'IterFeaturesTests/Map/**','Packages/Iter/Package.swift'],[]),
 'M2':([S+'IterMap/Mac/**',S+'IterMap/Overlays/**',S+'IterMap/Controls/**'],[]),
 'U':(['Design/tokens.json','Design/TOKENS.md',S+'IterUI/Tokens/**',S+'IterUI/Score/**',S+'IterUI/Text/**',S+'IterUI/Status/**',S+'IterUI/Rows/**',S+'IterUI/Timeline/**',S+'IterUI/Light/**',S+'IterUI/Modules/**',S+'IterUI/Resources/**',T+'IterUITests/**'],[]),
 'N':([S+'IterSources/Providers/SearchCompleting.swift',S+'IterFeatures/App/AppNavigator.swift',S+'IterFeatures/App/AppRoute.swift',S+'IterFeatures/App/LaunchOptions.swift',S+'IterFeatures/App/AppContainer+Live.swift',S+'IterFeatures/App/IterPerf.swift',S+'IterFeatures/Sample/SampleCompleter.swift',T+'IterFeaturesTests/App/**',T+'IterFeaturesTests/Sample/**'],[]),
 'P':([S+'IterPlan/Schedule/Scheduler.swift',S+'IterPlan/Schedule/ScheduleTypes.swift',S+'IterFeatures/Build/BuildValues.swift',S+'IterFeatures/Build/BuildRowFactory.swift',S+'IterGoActivity/GoSnapshotSamples.swift',T+'IterPlanTests/**',T+'IterFeaturesTests/Build/**',T+'IterGoActivityTests/**',T+'IterGoTests/**',T+'IterScreensTests/Build/**',T+'IterScreensTests/Go*.swift','Tests/Hosted/iOS/Go/**'],[]),
 'F1':([S+'IterFeatures/Find/FindModel.swift',S+'IterFeatures/Find/FindScores.swift',S+'IterFeatures/Find/FindTypes.swift',S+'IterFeatures/Find/FindModel+Results.swift',S+'IterFeatures/Find/RecentSearches.swift',S+'IterFeatures/Library/LibraryRows.swift',S+'IterFeatures/Library/LibraryModel.swift',T+'IterFeaturesTests/Find/**',T+'IterFeaturesTests/Library/**'],[]),
 'C1':([S+'IterFeatures/Conditions/ConditionsModel.swift',S+'IterFeatures/Conditions/ConditionsDerivation.swift',S+'IterFeatures/Conditions/ConditionsTypes.swift',S+'IterConditions/ReportAssembler.swift',T+'IterFeaturesTests/Conditions/**',T+'IterConditionsTests/**'],[]),
 'T':(['scripts/**','Rig/**'],[]),
 'S':([S+'IterScreens/Panel/**',T+'IterScreensTests/Panel/**'],[]),
 'I':(['iOS/Sources/Shell2/**','iOS/Sources/App/IterIOSApp.swift','project-ios.yml','Tests/Hosted/iOS/Shell2/**'],[]),
 'A':(['Mac/Sources/Shell2/**','Mac/Sources/App/AppShell.swift','project.yml','Tests/Hosted/Mac/Shell2Tests.swift'],[]),
}
new1=[S+'IterSources/Providers/SearchCompleting.swift',S+'IterFeatures/App/IterPerf.swift',S+'IterFeatures/Sample/SampleCompleter.swift',S+'IterFeatures/Find/RecentSearches.swift',S+'IterMap/Core/IterMapCoordinator.swift',S+'IterMap/iOS/IterMapView.swift',S+'IterMap/Mac/IterMapView.swift',S+'IterMap/Overlays/RouteOverlay.swift',S+'IterMap/Controls/MapControlCluster.swift',S+'IterFeatures/Map/MapSession.swift',S+'IterScreens/Panel/HomeView.swift',T+'IterGoTests/GoSampleLightTests.swift','iOS/Sources/Shell2/PhoneShell2.swift','Mac/Sources/Shell2/MainWindow2.swift','Tests/Hosted/Mac/Shell2Tests.swift',S+'IterUI/Status/StatusLabel.swift']
check('PHASE 1', p1, new1, [])
# Wave D starts once S's review fixes are merged: I, A, N and S have finished, and M1 hands Package.swift to V, which adds the IterShell target.
# Y (planned legs in memory; a fit's room) and the trip-costs team's rows marked "now" in wave 2R run here too: the files they take
# from finished workers (M1, P) are excluded from those workers.
TC_NOW={
 'TC1':([S+'IterCosts/**',T+'IterCostsTests/**','Tools/epa/**','Tools/regions/**'],[]),
 'TC2':([S+'IterPlan/Schedule/Scheduler.swift',S+'IterPlan/Schedule/ScheduleTypes.swift',T+'IterPlanTests/**'],[]),
 'TC3':([S+'IterFeatures/Costs/**',T+'IterFeaturesTests/Costs/**'],[]),
 'TC4':([S+'IterScreens/Costs/**',T+'IterScreensTests/Costs/**','Design/snapshots/redesign/costs/**'],[]),
 'TC6':([S+'IterSourcesLive/EIA/**',S+'IterSources/Providers/FuelPriceProviding.swift',T+'IterSourcesLiveTests/EIA/**'],[]),
}
Y_FILES=[S+'IterFeatures/Build/PlannedLegStore.swift',S+'IterFeatures/Build/BuildModel+Conditions.swift',S+'IterFeatures/App/AppContainer.swift',S+'IterFeatures/App/AppContainer+Live.swift',
 S+'IterGo/Engine/GoEngine.swift',S+'IterGo/Engine/GoEngineState.swift',T+'IterFeaturesTests/Build/PlannedLegMemoryTests.swift',T+'IterFeaturesTests/Build/BuildPlannedLegsTests.swift',
 S+'IterMap/Core/MapController+Camera.swift',S+'IterFeatures/Map/MapSession+Camera.swift',S+'IterFeatures/Map/CameraCommand.swift',
 T+'IterMapTests/CameraFramingHostTests.swift',T+'IterFeaturesTests/Map/MapSessionFramingTests.swift','docs/ARCHITECTURE.md','docs/DATA-PROVIDERS.md']
V_MAP=[S+'IterFeatures/Map/MapSession.swift',T+'IterFeaturesTests/Map/MapSessionTests.swift']
p1d={k:v for k,v in p1.items() if k not in ('I','A','N','S')}
p1d['M1']=([f for f in p1['M1'][0] if f!='Packages/Iter/Package.swift'],Y_FILES+V_MAP)
p1d['P']=([f for f in p1['P'][0] if f not in (S+'IterPlan/Schedule/Scheduler.swift',S+'IterPlan/Schedule/ScheduleTypes.swift',T+'IterPlanTests/**')],Y_FILES+['Tests/Hosted/**'])   # Tests/Hosted to V2
# V (shell consolidation) is merged (a706319e). V2, the second shell pass (branch redesign-shell2), takes the shells and Home now;
# phase 2's F and X take these files after V2 has merged. E1 (the source size cap) may be built from now.
p1d['V2']=(['iOS/Sources/Shell2/**','Mac/Sources/Shell2/**',S+'IterShell/**',T+'IterShellTests/**','Tests/Hosted/**',
            S+'IterScreens/Panel/PanelRoot.swift',S+'IterScreens/Panel/Support/PanelChrome.swift',S+'IterScreens/Panel/Support/HomeParts.swift',
            S+'IterScreens/Panel/Support/HomeRows.swift',S+'IterScreens/Panel/HomeView.swift','Design/snapshots/redesign/screens/**',
            S+'IterFeatures/App/AppNavigator*.swift',S+'IterFeatures/App/PanelPathSplit.swift']+V_MAP,[])
E1_FILES=[S+'IterSources/Core/SourceDescriptor.swift',S+'IterSources/HTTP/**',T+'IterSourcesTests/SourceHTTPTests.swift',T+'IterSourcesTests/SourceHTTPBodyCapTests.swift']
p1d['E1']=(E1_FILES,[])
p1d['Y']=(Y_FILES,[])
p1d.update(TC_NOW)
new1d=[S+'IterShell/ShellModels.swift',T+'IterShellTests/PanelPathSplitByKindTests.swift',T+'IterFeaturesTests/Build/PlannedLegMemoryTests.swift',
 S+'IterCosts/Costs/TripCosts.swift',S+'IterCosts/Costs/FuelPriceResolver.swift',S+'IterCosts/Costs/FuelRegions.swift',T+'IterCostsTests/MontanaTests.swift','Tools/epa/pack-epa.sh','Tools/regions/README.md',
 S+'IterFeatures/Costs/TripCostsModel.swift',S+'IterScreens/Costs/CostsBar.swift',S+'IterSourcesLive/EIA/EIAFuelPrices.swift',S+'IterSources/Providers/FuelPriceProviding.swift',T+'IterSourcesLiveTests/EIA/EIAParserTests.swift']
new1d+=[T+'IterSourcesTests/SourceHTTPBodyCapTests.swift',S+'IterScreens/Panel/Support/HomeRows.swift']
check('PHASE 1, wave D', p1d, new1d, [])
# Wave D once Y (redesign-legs) has merged: Z takes Y's camera files and the map's core, the pins and the session's tests; the map
# session itself (MapSession.swift, MapSessionTests.swift) and the two hosted Go tests stay V2's until V2 has merged, when they pass
# to Z whole (a hand-over, no overlap). M1 and Y have finished: their files that Z takes are excluded from them.
Z_FILES=[S+'IterFeatures/Map/MapSession+Camera.swift',S+'IterFeatures/Map/CameraCommand.swift',S+'IterFeatures/Map/MapLayers+Models.swift',
         S+'IterMap/Core/**',T+'IterMapTests/**',T+'IterFeaturesTests/Map/**']
p1z={k:v for k,v in p1d.items() if k!='Y'}
p1z['M1']=(p1d['M1'][0],p1d['M1'][1]+Z_FILES)
V2_GRANTED=[S+'IterFeatures/Map/MapSession+Camera.swift',T+'IterFeaturesTests/Map/MapSessionFirstLaunchTests.swift',T+'IterFeaturesTests/Map/MapSessionSearchIdentityTests.swift',
            S+'IterFeatures/Find/FindModel+SearchIdentity.swift',S+'IterScreens/Panel/TripView.swift',S+'IterScreens/Panel/Support/PanelModels.swift',
            T+'IterScreensTests/Panel/PanelBar*Tests.swift',T+'IterScreensTests/Panel/PanelHomeOrderTests.swift',T+'IterScreensTests/Panel/PanelPromptTests.swift',
            T+'IterScreensTests/Panel/PanelStopRowTests.swift',T+'IterFeaturesTests/App/AppNavigatorSecondPassTests.swift']   # RV2-S4, granted as they stand (R14-7)
p1z['V2']=(p1d['V2'][0]+V2_GRANTED,[])
p1z['Z']=(Z_FILES,[T+'IterFeaturesTests/Map/MapSessionTests.swift']+V2_GRANTED)
# Jobs merged (55c987f9). Rmguard (redesign-rmguard) holds the three scripts with deletes and TESTING.md; the trip-costs team's G13
# holds scripts/test-ios-package.sh and TESTING-iOS.md, where its paragraphs are (ruled 05:32Z and 06:19Z); merged at 0cf63dff.
RMGUARD=['scripts/updater-e2e.sh','scripts/render.sh','scripts/release.sh','TESTING.md']
p1z['Rmguard']=(RMGUARD,[])
p1z['TC-G13']=(['scripts/test-ios-package.sh','TESTING-iOS.md'],[])
p1z['TC-G20']=([S+'IterModel/PrivateStayField.swift',T+'IterModelTests/PrivateStayFieldTests.swift'],[])   # may land before V6
p1z['TC-G10G12']=([S+'IterScreens/Panel/Support/PlaceModules.swift'],[])   # grants G10 and G12, separate commits
# Snapflake merged (cb3c652a); Find-race takes its test support and the Find folders.
p1z['FindRace']=([T+'IterScreensTests/Support/**',S+'IterFeatures/Find/**',T+'IterFeaturesTests/Find/**'],V2_GRANTED)
if 'F1' in p1z: p1z['F1']=(p1z['F1'][0],p1z['F1'][1]+[S+'IterFeatures/Find/**',T+'IterFeaturesTests/Find/**'])   # F1 has finished
if 'T' in p1z: p1z['T']=(p1z['T'][0],p1z['T'][1]+RMGUARD+['scripts/test-ios-package.sh'])
check('PHASE 1, wave D after Y', p1z, [S+'IterModel/PrivateStayField.swift',T+'IterModelTests/PrivateStayFieldTests.swift']+[f for f in new1d if f!=T+'IterFeaturesTests/Build/PlannedLegMemoryTests.swift']+[T+'IterFeaturesTests/Map/MapSessionRevealTests.swift'], [])
p2={
 'F':([S+'IterFeatures/Find/**',S+'IterFeatures/Library/**',S+'IterScreens/Panel/Home*',S+'IterScreens/Panel/Support/Home*',S+'IterScreens/Panel/Suggestions*',S+'IterScreens/Panel/Results*',S+'IterScreens/Find/**',S+'IterScreens/Library/**',T+'IterFeaturesTests/Find/**',T+'IterFeaturesTests/Library/**',T+'IterScreensTests/Find/**',T+'IterScreensTests/Library/**'],[S+'IterScreens/Library/Sheets.swift']),
 'C':([S+'IterFeatures/Conditions/**',S+'IterScreens/Panel/PlaceCard*',S+'IterScreens/Panel/Support/Place*',S+'IterScreens/Panel/Modules/**',S+'IterScreens/Conditions/**',T+'IterFeaturesTests/Conditions/**',T+'IterScreensTests/Conditions/**'],[]),
 'B':([S+'IterFeatures/Build/**',S+'IterUI/Text/TripText.swift',S+'IterScreens/Panel/Trip*',S+'IterScreens/Panel/Support/TripTimeline.swift',S+'IterScreens/Panel/AddStopPage.swift',S+'IterScreens/Panel/DayPage.swift',S+'IterScreens/Panel/SidebarLibrary.swift',S+'IterScreens/Panel/Support/TripEditActions.swift',S+'IterScreens/Panel/Support/DayTimelineView.swift',S+'IterScreens/Panel/Support/StopDetailsSection.swift',S+'IterScreens/Build/**',S+'IterScreens/Phone/**',S+'IterScreens/Library/Sheets.swift',S+'IterScreens/Sheets/**',T+'IterFeaturesTests/Build/**',T+'IterScreensTests/Build/**',T+'IterScreensTests/Phone/**',T+'IterScreensTests/Sheets/**',T+'IterPlanTests/**'],[T+'IterPlanTests/LiveScheduleTests.swift',T+'IterPlanTests/LiveScheduleGoTests.swift']),
 'G':([S+'IterPlan/Live/LiveSchedule.swift',S+'IterFeatures/Go/**',S+'IterScreens/Panel/Go*',S+'IterScreens/Panel/Support/GoTray*',S+'IterScreens/Go/**','iOS/Sources/Go/**',T+'IterPlanTests/LiveSchedule*Tests.swift',T+'IterGoTests/**',T+'IterFeaturesTests/Go/**',T+'IterFeaturesTests/Go*.swift',T+'IterScreensTests/Go*.swift','Tests/Hosted/iOS/Go/**','Tests/Hosted/iOS/GoWiring/**'],[]),
 'X':(['iOS/Sources/**','Mac/Sources/**',S+'IterMap/**',S+'IterFeatures/Map/**',S+'IterFeatures/App/**',S+'IterFeatures/Sample/**',S+'IterFeatures/Settings/**',S+'IterFeatures/Sharing/**',S+'IterScreens/Panel/PanelRoot*',S+'IterScreens/Panel/Support/**',S+'IterScreens/Maps/**',S+'IterScreens/*.swift',S+'IterUI/**','Tests/Hosted/**',T+'IterUITests/**',T+'IterMapTests/**',T+'IterFeaturesTests/App/**',T+'IterFeaturesTests/Map/**',T+'IterFeaturesTests/Sample/**',T+'IterFeaturesTests/Settings/**',T+'IterFeaturesTests/Sharing/**',T+'IterScreensTests/Maps/**',T+'IterScreensTests/Panel/**',T+'IterScreensTests/Support/**',T+'IterScreensTests/HarnessTests.swift',T+'IterScreensTests/SampleDataTextTests.swift','project.yml','project-ios.yml','Packages/Iter/Package.swift'],['iOS/Sources/Go/**',S+'IterUI/Text/TripText.swift','Tests/Hosted/iOS/Go/**','Tests/Hosted/iOS/GoWiring/**',S+'IterScreens/Panel/Home*',S+'IterScreens/Panel/Suggestions*',S+'IterScreens/Panel/Results*',S+'IterScreens/Panel/PlaceCard*',S+'IterScreens/Panel/Modules/**',S+'IterScreens/Panel/Trip*',S+'IterScreens/Panel/Go*',S+'IterScreens/Panel/Support/Home*',S+'IterScreens/Panel/Support/Place*',S+'IterScreens/Panel/Support/GoTray*',S+'IterScreens/Panel/Support/TripTimeline.swift',S+'IterScreens/Panel/Support/TripEditActions.swift',S+'IterScreens/Panel/Support/DayTimelineView.swift',S+'IterScreens/Panel/Support/StopDetailsSection.swift']),   # wave 1's G-A files go to B (round 22a)
 'T':(['scripts/**','Rig/**'],[]),
}
for k in ('TC1','TC3','TC4','TC6'): p2[k]=TC_NOW[k]
p2['TC9-author']=([S+'IterFeatures/TripAI/**',T+'IterFeaturesTests/TripAI/**',S+'IterScreens/TripAI/**',T+'IterScreensTests/TripAI/**'],[])   # G2 widened (W1): the TripAI folders in phase 2's scope, the owner wave 2R names (round 21a)
new2=[S+'IterScreens/Panel/HomeView.swift',S+'IterScreens/Panel/SuggestionsView.swift',S+'IterScreens/Panel/ResultsView.swift',S+'IterScreens/Panel/PlaceCardView.swift',S+'IterScreens/Panel/Modules/NextLight.swift',S+'IterScreens/Panel/TripView.swift',S+'IterScreens/Panel/GoTrayView.swift',S+'IterScreens/Panel/PanelRoot.swift',S+'IterScreens/Panel/Support/PanelStyle.swift',S+'IterScreens/Sheets/ScoreLegendSheet.swift',S+'IterMap/Core/IterMapCoordinator.swift',S+'IterFeatures/Map/MapSession.swift','iOS/Sources/Shell2/PhoneShell2.swift','Mac/Sources/Shell2/MainWindow2.swift',T+'IterScreensTests/Panel/HomeTests.swift',S+'IterUI/Status/StatusLabel.swift',S+'IterFeatures/Find/RecentSearches.swift',S+'IterCosts/Costs/TripCosts.swift',S+'IterFeatures/Costs/TripCostsModel.swift',S+'IterScreens/Costs/CostsBar.swift',T+'IterScreensTests/Costs/CostsBarTests.swift']
scope2=[S+'IterScreens/**',S+'IterUI/**',S+'IterFeatures/**',S+'IterMap/**','Mac/Sources/**','iOS/Sources/**','Tests/Hosted/**',T+'IterScreensTests/**',T+'IterUITests/**',T+'IterFeaturesTests/**',T+'IterPlanTests/**',T+'IterGoTests/**']
check('PHASE 2', p2, new2, scope2)
# Wave 2R, the road core: after phase 2's B has landed, before phase 3. The lead's B2, J, T; the trip-costs team's TC1 to TC8.
p2r={
 'TC1':TC_NOW['TC1'],'TC3':TC_NOW['TC3'],'TC4':TC_NOW['TC4'],'TC6':TC_NOW['TC6'],
 'TC5':([S+'IterSources/Registry/SourceCatalogue.swift',S+'IterSources/Registry/Attribution.swift','docs/DATA-PROVIDERS.md',
        T+'IterSourcesTests/SourceRegistryTests.swift',S+'IterModel/Provenance.swift',S+'IterFeatures/Settings/SettingsModel.swift'],[]),   # G7, G8
 'TC7':([S+'IterModel/Trip.swift',S+'IterStore/Schema/**',S+'IterStore/Mapping/RecordMapping.swift',S+'IterStore/Documents/ITERFileV2.swift',S+'IterStore/Repositories/TripRepository.swift',T+'IterStoreTests/Migration/**'],[]),
 'TC8':([S+'IterScreens/Panel/TripView.swift',S+'IterScreens/Panel/PlaceCardView.swift',S+'IterScreens/Panel/GoTrayView.swift',S+'IterScreens/Panel/Support/HomeParts.swift'],
        [S+'IterScreens/Panel/TripView.swift']),   # TripView.swift: TL first, merged, then TC8 (a hand-over, R14-1)
 'B2':([S+'IterFeatures/Build/**',T+'IterFeaturesTests/Build/**'],[]),
 'J':([S+'IterFeatures/App/AppRoute.swift',S+'IterFeatures/App/AppNavigator.swift',S+'IterFeatures/App/Preferences.swift',S+'IterFeatures/App/LaunchOptions.swift',S+'IterFeatures/App/PanelPathSplit.swift',
        S+'IterScreens/Panel/PanelRoot.swift',S+'IterScreens/Panel/Support/PanelModels.swift',S+'IterShell/**','iOS/Sources/Shell2/**','Mac/Sources/Shell2/**',
        'iOS/Sources/Settings/**','Mac/Sources/Settings/**','Packages/Iter/Package.swift',T+'IterFeaturesTests/App/**',T+'IterShellTests/**',
        'Tests/Hosted/Mac/Shell2*','Tests/Hosted/iOS/Shell2/**',T+'IterScreensTests/Panel/PanelRoutes*.swift','Tests/Hosted/Mac/CostsHostTests.swift','Tests/Hosted/iOS/CostsHostTests.swift'],
       [T+'IterFeaturesTests/App/EIAWiringTests.swift']),
 'K':([S+'IterUI/Timeline/**',T+'IterUITests/**',T+'IterScreensTests/Panel/PanelScreenTests.swift','Design/tokens.json','Design/TOKENS.md',S+'IterUI/Tokens/IterColor.swift'],[T+'IterUITests/FactPairs*']),   # split from J (R14-1); G9's test excepted; PanelScreenTests.swift: K first, then J (Friday lines) and TL (timeline lines) in either order (ruling 18), a sequenced hand-on
 'TL':([S+'IterScreens/Panel/Support/TripTimeline.swift',S+'IterScreens/Panel/TripView.swift',T+'IterScreensTests/Panel/TripTimeline*.swift','Design/snapshots/redesign/screens/k5-*'],[]),
 'E1':(E1_FILES,[]),   # R9-3, if not already merged in wave D
 'E2':([S+'IterFeatures/App/AppContainer+Live.swift',S+'IterFeatures/App/AppWiring.swift',S+'IterFeatures/App/AppContainer.swift',T+'IterFeaturesTests/App/EIAWiringTests.swift',
        'Tests/Hosted/Mac/BundledDataTests.swift','Tests/Hosted/iOS/BundledDataTests.swift'],[]),   # R9-4; widened (R14-1)
 'T':(['scripts/**','Rig/**','docs/redesign/RIG.md','TESTING.md',S+'IterFeatures/Sample/**',T+'IterFeaturesTests/Sample/**','iOS/Sources/App/IterIOSApp.swift','Mac/Sources/App/AppShell.swift',
       'Tests/Hosted/Mac/RigSentinelTests.swift','Tests/Hosted/iOS/RigSentinelTests.swift'],[]),
 'HT':(['Tests/Hosted/Mac/CostsHandChecks*','Tests/Hosted/iOS/CostsHandChecks*'],[]),   # after TC8 (ruling 14 (c))   # widened (R14-1); one line each in the two app files
 'TC-G10G12':([S+'IterScreens/Panel/Support/PlaceModules.swift'],[]),   # grants G10 and G12
 'TC-G14-G18':([S+'IterAI/FoundationModelsLanguageModel.swift',S+'IterPlan/Live/OfflineETA.swift',S+'IterPlan/Live/PolylineProjection.swift',S+'IterPlan/Live/Leg+Split.swift',S+'IterPlan/Live/DetourEstimate.swift',S+'IterDiscovery/DiscoveryNames.swift',
                S+'IterSources/Providers/PointOfInterestSearching.swift',S+'IterSourcesLive/Apple/MapKitCategorySearch.swift',T+'IterSourcesLiveTests/Apple/MapKitCategorySearchTests.swift',
                S+'IterFeatures/Conditions/ConditionsModel.swift',S+'IterFeatures/Conditions/ConditionsDerivation.swift',
                S+'IterPlan/Schedule/Scheduler.swift']+[S+'IterModel/PrivateStayField.swift',T+'IterModelTests/PrivateStayFieldTests.swift'],[]),   # grants G14 to G20 (R14-4, R14-6, R15-7); G19's Build caller lands before B2 starts, inside B2's folder
 'TC9-author':([S+'IterTripAI/**',T+'IterTripAITests/**',S+'IterFeatures/TripAI/**',T+'IterFeaturesTests/TripAI/**',S+'IterScreens/TripAI/**',T+'IterScreensTests/TripAI/**','Design/snapshots/redesign/tripai/**'],[]),   # G2 widened (W1)
 'R':([S+'IterSources/Providers/ProviderProtocols.swift',S+'IterSourcesLive/Apple/MapKitDirections.swift',S+'IterGo/Engine/GoEngine.swift',S+'IterGo/ETA/ETARefresher.swift',
       T+'IterSourcesLiveTests/Apple/MapKitTests.swift',T+'IterSourcesTests/RoutePreferencesTests.swift',
       'iOS/Sources/Go/GoController.swift',S+'IterFeatures/Go/StoreRunPersistence.swift',S+'IterGo/Engine/GoTripInput.swift',S+'IterFeatures/Go/GoTripInputBuilder.swift',T+'IterGoTests/GoRoutePreferencesTests.swift',T+'IterFeaturesTests/Go/IdleWidgetSnapshotTests.swift'],[]),   # R12-1; widened (R14-1; the Go test file's name is the worker's)
}
new2r=[S+'IterPlan/Live/PolylineProjection.swift',S+'IterPlan/Live/Leg+Split.swift',S+'IterPlan/Live/DetourEstimate.swift','Tests/Hosted/iOS/CostsHandChecksTests.swift',S+'IterModel/PrivateStayField.swift',T+'IterModelTests/PrivateStayFieldTests.swift']+['Tests/Hosted/Mac/BundledDataTests.swift','Tests/Hosted/iOS/CostsHostTests.swift',T+'IterGoTests/GoRoutePreferencesTests.swift',T+'IterFeaturesTests/Go/IdleWidgetSnapshotTests.swift',T+'IterScreensTests/Panel/TripTimelineRowsTests.swift',T+'IterSourcesTests/RoutePreferencesTests.swift',T+'IterSourcesTests/SourceHTTPBodyCapTests.swift',T+'IterFeaturesTests/App/EIAWiringTests.swift',S+'IterStore/Schema/IterSchemaV6.swift',T+'IterStoreTests/Migration/V5ToV6Tests.swift',S+'IterScreens/Costs/TripSummaryView.swift',S+'IterFeatures/Costs/GarageModel.swift']
check('WAVE 2R', p2r, new2r, [])
# Phase 3, the Maps functions, with the trip-costs team's TC9 and TC10.
p3={
 'Q':([S+'IterScreens/Panel/Results*',S+'IterSourcesLive/Apple/MapKitSearchCompleter.swift',S+'IterSourcesLive/Apple/MapKitPlaceSearch.swift',S+'IterDiscovery/AreaResolution.swift',S+'IterFeatures/Find/**',S+'IterScreens/Panel/Suggestions*',S+'IterScreens/Panel/Home*',S+'IterScreens/Panel/Support/Home*',S+'IterScreens/Panel/Trip*',S+'IterScreens/Sheets/**',T+'IterSourcesLiveTests/Apple/**',T+'IterFeaturesTests/Find/**'],[]),
 'L':([S+'IterMap/**',S+'IterFeatures/Map/**',S+'IterFeatures/App/Preferences.swift',T+'IterMapTests/**',T+'IterFeaturesTests/Map/**'],[]),
 'K':([S+'IterScreens/Panel/PlaceCard*',S+'IterScreens/Panel/Modules/**',S+'IterScreens/Look/**'],[]),
 'H':([S+'IterGo/Handoff/**'],[]),
 'A':(['Mac/Sources/**','Tests/Hosted/Mac/**'],['Mac/Sources/App/IterShortcuts.swift']),
 'TC9':([S+'IterTripAI/**',T+'IterTripAITests/**',S+'IterFeatures/TripAI/**',T+'IterFeaturesTests/TripAI/**',S+'IterScreens/TripAI/**',T+'IterScreensTests/TripAI/**','Design/snapshots/redesign/tripai/**'],[]),
 'TC10':([S+'IterIntents/**',T+'IterIntentsTests/**','iOS/Sources/App/IterShortcuts.swift','Mac/Sources/App/IterShortcuts.swift'],[]),
 'T':(['scripts/**','Rig/**'],[]),
}
new3=[S+'IterSourcesLive/Apple/MapKitSearchCompleter.swift',S+'IterTripAI/CorridorRequest.swift',S+'IterIntents/IterAppShortcuts.swift','iOS/Sources/App/IterShortcuts.swift','Mac/Sources/App/IterShortcuts.swift',S+'IterScreens/Look/LookAroundModule.swift']
check('PHASE 3', p3, new3, [])
