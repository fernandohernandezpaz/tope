// Tests for the pure helpers of the SMC access.

import Testing
@testable import TopeCore

@Test func fourCCOfCHIE() {
    #expect(fourCC("CHIE") == 0x4348_4945)
}
