# examples/app-runtime

アプリ側で Parameter Store を読むコードです。Next.js などのアプリにコピーして使います。このディレクトリだけではアプリとして起動しません。

| ファイル | 役割 | アプリへのコピー |
| --- | --- | --- |
| [`lib/runtime-env.ts`](lib/runtime-env.ts) | 読み取りの本体 | そのままコピーする |
| [`lib/env.ts`](lib/env.ts) | 読む名前の宣言 | 名前をアプリに合わせる |
| [`app/api/example/route.ts`](app/api/example/route.ts) | Next.js の Route Handler での使い方 | 参考 |
| [`lib/runtime-env.test.ts`](lib/runtime-env.test.ts) | `runtime-env.ts` のテスト | 不要 |

アプリには次の 2 つのパッケージを入れます。確かめた版は [`package.json`](package.json) にあります。

```sh
npm install @aws-sdk/client-ssm @vercel/oidc-aws-credentials-provider
```

このディレクトリでテストする場合は、Node.js 26 で `npm ci` → `npm run typecheck` → `npm test` を実行します。
