# Fügt dem Xcode-Projekt in der CI ein UI-Test-Ziel hinzu (absichtlich nicht im Projekt gespeichert).
# Aufruf im Ordner app: ruby tool/ios_wecktest.rb
require "xcodeproj"

pfad = "ios/Runner.xcodeproj"
projekt = Xcodeproj::Project.open(pfad)
runner = projekt.targets.find { |t| t.name == "Runner" }
ziel = projekt.new_target(:ui_test_bundle, "WeckTest", :ios, "17.0")
gruppe = projekt.main_group.new_group("WeckTest", "WeckTest")
ziel.add_file_references([gruppe.new_file("WeckTest.swift")])
ziel.add_dependency(runner)
ziel.build_configurations.each do |c|
  c.build_settings.merge!(
    "PRODUCT_BUNDLE_IDENTIFIER" => "io.github.kaihrschmidpixel.wecker.wecktest",
    "PRODUCT_NAME" => "$(TARGET_NAME)",
    "TEST_TARGET_NAME" => "Runner",
    "GENERATE_INFOPLIST_FILE" => "YES",
    "SWIFT_VERSION" => "5.0",
    "CODE_SIGNING_ALLOWED" => "NO",
  )
end
projekt.save

schema = Xcodeproj::XCScheme.new("#{pfad}/xcshareddata/xcschemes/Runner.xcscheme")
schema.test_action.testables = []
schema.add_test_target(ziel)
schema.save_as(pfad, "WeckTest", true)
