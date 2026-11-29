import { defineConfig } from 'astro/config';
import cloudflare from '@astrojs/cloudflare';
import preact from '@astrojs/preact';

// かけら帳は認証の裏の書き物道具なので SSR（API も同じ Worker に載せる）。
export default defineConfig({
  output: 'server',
  adapter: cloudflare({
    // astro dev でも .dev.vars と D1/R2 のローカル実体を locals.runtime.env に流し込む
    // KAKERA_PERSIST_TO があるときだけ、ローカルの D1/R2 をそこに置く（ios の make dev-up が検証用の ios/build/fixture/kakera を渡す）。
    // 無ければ今までどおり .wrangler/state（wrangler d1 execute --persist-to X と同じく X/v3 を使う）
    platformProxy: process.env.KAKERA_PERSIST_TO
      ? { enabled: true, persist: { path: `${process.env.KAKERA_PERSIST_TO}/v3` } }
      : { enabled: true },
  }),
  integrations: [preact()],
  devToolbar: { enabled: false },
});
