// Run after `npx cap add android`: camera permission, version, app icon.
import { readFileSync, writeFileSync, cpSync, existsSync, readdirSync, rmSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const app = join(root, 'android', 'app');
const main = join(app, 'src', 'main');
if (!existsSync(main)) throw new Error('Run `npx cap add android` first');

const edit = (file, fn) => writeFileSync(file, fn(readFileSync(file, 'utf8')));

edit(join(main, 'AndroidManifest.xml'), (xml) => {
  const add = [
    '<uses-permission android:name="android.permission.CAMERA" />',
    '<uses-feature android:name="android.hardware.camera" android:required="false" />',
  ].filter((line) => !xml.includes(line));
  return xml.replace('</manifest>', `    ${add.join('\n    ')}\n</manifest>`);
});

const { version } = JSON.parse(readFileSync(join(root, 'package.json')));
const [major, minor, patch] = version.split('.').map(Number);
const code = major * 10000 + minor * 100 + patch;
edit(join(app, 'build.gradle'), (g) => g
  .replace(/versionCode \d+/, `versionCode ${code}`)
  .replace(/versionName "[^"]*"/, `versionName "${version}"`));

cpSync(join(root, 'resources', 'android'), join(main, 'res'), { recursive: true });
writeFileSync(join(main, 'res', 'values', 'ic_launcher_background.xml'),
  '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">#F2B84B</color>\n</resources>\n');
// Launch screen: the app's colours and icon instead of Capacitor's logo.
const res = join(main, 'res');
for (const dir of readdirSync(res).filter((d) => d.startsWith('drawable'))) {
  rmSync(join(res, dir, 'splash.png'), { force: true });
}
writeFileSync(join(res, 'drawable', 'splash.xml'), `<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item><color android:color="#0F1115" /></item>
    <item android:width="160dp" android:height="160dp" android:gravity="center">
        <bitmap android:src="@mipmap/ic_launcher" />
    </item>
</layer-list>
`);
console.log(`android ready: ${version} (${code})`);
