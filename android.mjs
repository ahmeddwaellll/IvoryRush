import {readFileSync, writeFileSync} from 'node:fs'
const base='android/app/src/main/'
const edit=(path,fn)=>writeFileSync(path,fn(readFileSync(path,'utf8')))
edit(base+'AndroidManifest.xml',s=>s
  .replace('android:name=".MainActivity"','android:name=".MainActivity" android:screenOrientation="portrait"')
  .replace('android:allowBackup="true"','android:allowBackup="false"')
  .replaceAll(/@mipmap\/ic_launcher(_round)?/g,'@drawable/ivory')
  .replace('<uses-permission android:name="android.permission.INTERNET" />',''))
writeFileSync(base+'res/drawable/ivory.xml',`<vector xmlns:android="http://schemas.android.com/apk/res/android"
 android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
 <path android:fillColor="#135BFF" android:pathData="M0,0H108V108H0Z"/>
 <path android:fillColor="#FFFFFF" android:pathData="M28,36h15v40h-15Z M47,26h14v40h-14Z M65,36h15v40h-15Z"/>
 <path android:fillColor="#101522" android:pathData="M37,36h12v23h-12Z M59,36h12v23h-12Z"/>
</vector>`)
edit(base+'res/values/styles.xml',s=>s.replace('@drawable/splash','#c6e6ff')
  .replace('android:background">@null','android:background">#c6e6ff')
  .replace('parent="Theme.SplashScreen">','parent="Theme.SplashScreen"><item name="windowSplashScreenBackground">#c6e6ff</item><item name="windowSplashScreenAnimatedIcon">@drawable/ivory</item>'))
edit('android/app/build.gradle',s=>s.replace('versionCode 1','versionCode '+Number(process.env.GITHUB_RUN_NUMBER||1))
  .replace(/versionName ".*"/,'versionName "0.2.'+Number(process.env.GITHUB_RUN_NUMBER||1)+'"'))

const java=base+'java/com/ahmeddwaellll/ivoryrush/'
writeFileSync(java+'MusicFolder.java',readFileSync('MusicFolder.java'))
writeFileSync(java+'MainActivity.java',readFileSync('MainActivity.java'))
