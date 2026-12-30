#!/usr/bin/env python3
"""Generate native Flutter shells without overwriting the checked-in Dart source."""
from pathlib import Path
import shutil, tempfile, subprocess, re, plistlib, xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='quady_flutter_') as folder:
    base=Path(folder)/'shell'
    subprocess.run(['flutter','create','--platforms=android,ios','--org','com.quady','--project-name','swing_lab','--no-pub',str(base)],check=True)
    for name in ('android','ios'):
        target=ROOT/name
        if not target.exists(): shutil.copytree(base/name,target)
    if not (ROOT/'.metadata').exists() and (base/'.metadata').exists():
        shutil.copy2(base/'.metadata',ROOT/'.metadata')
# Apply the versioned native video frame channel to both generated shells.
activity=ROOT/'android/app/src/main/kotlin/com/quady/swing_lab/MainActivity.kt'
if not activity.is_file(): raise RuntimeError('Generated Android activity path changed')
shutil.copy2(ROOT/'tools/native/MainActivity.kt', activity)
shutil.copy2(ROOT/'tools/native/AppDelegate.swift', ROOT/'ios/Runner/AppDelegate.swift')
# Android 10 compatibility and application label.
a=ROOT/'android/app'
gradle=a/'build.gradle.kts'
if gradle.exists():
    text=gradle.read_text()
    if 'minSdk = flutter.minSdkVersion' not in text and 'minSdk = 29' not in text: raise RuntimeError('Cannot locate Android minSdk in generated Kotlin Gradle file')
    gradle.write_text(text.replace('minSdk = flutter.minSdkVersion','minSdk = 29'))
else:
    gradle=a/'build.gradle'
    text=gradle.read_text()
    text, count=re.subn(r'minSdkVersion\s+flutter\.minSdkVersion','minSdkVersion 29',text)
    if not count and not re.search(r'minSdkVersion\s+29',text): raise RuntimeError('Cannot locate Android minSdk in generated Groovy Gradle file')
    gradle.write_text(text)
manifest=a/'src/main/AndroidManifest.xml'
ns='http://schemas.android.com/apk/res/android';ET.register_namespace('android',ns)
xml=ET.parse(manifest)
xml.getroot().find('application').set('{'+ns+'}label','Quad-Y Swing Lab')
xml.write(manifest,encoding='utf-8',xml_declaration=True)
# iOS platform permissions, only local video capture/picker.
plist=ROOT/'ios/Runner/Info.plist'
info=plistlib.loads(plist.read_bytes())
info.update({'CFBundleDisplayName':'Quad-Y Swing Lab','NSCameraUsageDescription':'골프 스윙 동영상 촬영을 위해 카메라를 사용합니다.','NSMicrophoneUsageDescription':'스윙 동영상 촬영 중 기기의 녹음 기능을 사용합니다.','NSPhotoLibraryUsageDescription':'기존 스윙 영상을 선택해 분석하기 위해 사진 보관함에 접근합니다.'})
plist.write_bytes(plistlib.dumps(info,sort_keys=False))
proj=ROOT/'ios/Runner.xcodeproj/project.pbxproj'
text=proj.read_text();text,count=re.subn(r'IPHONEOS_DEPLOYMENT_TARGET\s*=\s*[0-9.]+\s*;','IPHONEOS_DEPLOYMENT_TARGET = 15.5;',text)
if not count: raise RuntimeError('Cannot locate iOS deployment target in generated Xcode project')
proj.write_text(text)
# Use a compatible CocoaPods setup for the pinned ML Kit Flutter bridge.
podfile=ROOT/'ios/Podfile'
podfile.write_text('''platform :ios, '15.5'
ENV['COCOAPODS_DISABLE_STATS'] = 'true'
project 'Runner', { 'Debug' => :debug, 'Profile' => :release, 'Release' => :release }
def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  raise "Run flutter pub get first" unless File.exist?(generated_xcode_build_settings_path)
  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT missing"
end
require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)
flutter_ios_podfile_setup
target 'Runner' do
  use_frameworks!
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
end
post_install do |installer|
  installer.pods_project.build_configurations.each do |config|
    config.build_settings['EXCLUDED_ARCHS[sdk=*]'] = 'armv7'
    config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.5'
  end
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.5'
    end
  end
end
''')
print('Native platform shells ready: Android 10+, iOS 15.5+.')
