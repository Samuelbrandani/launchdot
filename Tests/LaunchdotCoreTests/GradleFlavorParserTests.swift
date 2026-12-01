import XCTest
@testable import LaunchdotCore

final class GradleFlavorParserTests: XCTestCase {
    func testGroovyFlavorsWithNestedBlocksAndComments() {
        let source = """
        android {
            flavorDimensions "env"
            productFlavors {
                dev {
                    dimension "env"
                    applicationIdSuffix ".dev"
                    resValue "string", "app_name", "App Dev"
                }
                stage {
                    dimension "env"
                }
                // legacy {
                /* old {
                } */
                prod { dimension "env" }
            }
            buildTypes {
                release { minifyEnabled false }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "stage", "prod"])
    }

    func testKotlinCreateAndRegister() {
        let source = """
        android {
            productFlavors {
                create("dev") { dimension = "env" }
                register("stage") {
                    dimension = "env"
                }
                maybeCreate('prod').apply { }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "stage"])
    }

    func testNoProductFlavorsBlock() {
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: "android { defaultConfig { applicationId \"x\" } }"), [])
    }

    func testCommentedOutProductFlavorsBlock() {
        let source = """
        android {
            // productFlavors {
            //     dev { }
            // }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), [])
    }

    func testUrlInsideStringIsNotTreatedAsComment() {
        let source = """
        android {
            productFlavors {
                dev {
                    buildConfigField "String", "API", "\\"https://api.dev\\""
                }
                prod { }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "prod"])
    }

    func testDuplicateNamesAreReportedOnce() {
        let source = "android { productFlavors { dev { } dev { } } }"
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev"])
    }

    func testCRLFLineEndingsWithComments() {
        let source = [
            "android {",
            "    // flavors below",
            "    productFlavors {",
            "        // development",
            "        dev {",
            "            dimension \"env\"",
            "        }",
            "        prod { dimension \"env\" }",
            "    }",
            "}",
        ].joined(separator: "\r\n")
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "prod"])
    }

    func testCarriageReturnOnlyLineEndings() {
        let source = ["android {", "    productFlavors {", "        // c", "        dev { }", "        prod { }", "    }", "}"].joined(separator: "\r")
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "prod"])
    }

    func testAllmanStyleBraces() {
        let source = """
        android
        {
            productFlavors
            {
                dev
                {
                    dimension "env"
                }

                prod
                {
                }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "prod"])
    }
}
