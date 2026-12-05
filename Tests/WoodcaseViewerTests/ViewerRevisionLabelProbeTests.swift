//
//  ViewerRevisionLabelProbeTests.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseViewer

/// Review probe for the revision vocabulary in the viewer: `rev` is a node's revision, so a
/// document revision must not wear it.
struct ViewerRevisionLabelProbeTests {
    @Test("The artboard outline labels the document revision `docrev`",
          .disabled("3FPabh — viewer outline and activity rows print a docrev as `rev`"))
    func outlineHeaderSaysDocrev() {
        let html = ArtboardOutline(
            artboards: [], revision: "3f2a91c0d4e5b678", file: "a1b2c3", state: ViewState(), editors: [:]
        ).render()
        #expect(html.contains("docrev 3f2a…b678"), "\(html)")
    }

    @Test("An activity row labels its event's document revision `docrev`",
          .disabled("3FPabh — viewer outline and activity rows print a docrev as `rev`"))
    func activityRowSaysDocrev() {
        let html = ActivityRow(event: PreviewFixtures.event(secondsAgo: 60), clock: PreviewFixtures.clock).render()
        #expect(html.contains("docrev "), "\(html)")
    }
}
