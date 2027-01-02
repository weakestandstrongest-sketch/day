require 'xcodeproj'
pr = Xcodeproj::Project.open('ios/App/App.xcodeproj'); app = pr.targets.find { |t| t.name == 'App' }; g = pr.main_group.find_subpath('App', false)
%w[HibiGuard.swift GuardTest.swift].each { |n| r = g.new_reference(n); app.add_file_references([r]) }
app.build_configurations.each { |c| c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0' }
pr.save
