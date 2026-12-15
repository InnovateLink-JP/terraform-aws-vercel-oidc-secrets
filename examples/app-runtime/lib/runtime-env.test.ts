import assert from "node:assert/strict";
import test from "node:test";
import { createRuntimeEnv, type ParameterStore } from "./runtime-env.ts";

const path = "/example-app/preview";

function parameterStore(pages: { name: string; value: string }[][]): ParameterStore & { calls: number } {
  const store = {
    calls: 0,
    async getParametersByPath(input: Parameters<ParameterStore["getParametersByPath"]>[0]) {
      const index = input.NextToken === undefined ? 0 : Number(input.NextToken);
      assert.deepEqual(input, { Path: path, WithDecryption: true, Recursive: false, NextToken: input.NextToken });
      store.calls += 1;
      return {
        Parameters: pages[index].map(({ name, value }) => ({ Name: `${path}/${name}`, Value: value })),
        NextToken: index + 1 < pages.length ? String(index + 1) : undefined
      };
    }
  };
  return store;
}

test("reads declared names across pages", async () => {
  const env: Record<string, string | undefined> = { RUNTIME_ENV_PARAMETER_PATH: path };
  const store = parameterStore([[{ name: "API_KEY", value: "from-store" }], [{ name: "DATABASE_URL", value: "postgres://example" }]]);
  const runtimeEnv = createRuntimeEnv(["API_KEY", "DATABASE_URL"], { env, parameterStore: store });
  assert.equal(await runtimeEnv.get("API_KEY"), "from-store");
  assert.equal(await runtimeEnv.get("DATABASE_URL"), "postgres://example");
  assert.equal(store.calls, 2);
});

test("keeps values that are already set and ignores undeclared parameters", async () => {
  const env: Record<string, string | undefined> = { RUNTIME_ENV_PARAMETER_PATH: path, API_KEY: "from-vercel" };
  const store = parameterStore([[{ name: "API_KEY", value: "from-store" }, { name: "NODE_OPTIONS", value: "--require=/tmp/x.js" }]]);
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env, parameterStore: store });
  assert.equal(await runtimeEnv.get("API_KEY"), "from-vercel");
  assert.equal(env.NODE_OPTIONS, undefined);
});

test("fills names whose value is an empty string", async () => {
  const env: Record<string, string | undefined> = { RUNTIME_ENV_PARAMETER_PATH: path, API_KEY: "" };
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env, parameterStore: parameterStore([[{ name: "API_KEY", value: "from-store" }]]) });
  assert.equal(await runtimeEnv.get("API_KEY"), "from-store");
});

test("reads once for concurrent calls", async () => {
  const store = parameterStore([[{ name: "API_KEY", value: "from-store" }]]);
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: { RUNTIME_ENV_PARAMETER_PATH: path }, parameterStore: store });
  assert.deepEqual(await Promise.all([runtimeEnv.get("API_KEY"), runtimeEnv.get("API_KEY")]), ["from-store", "from-store"]);
  assert.equal(store.calls, 1);
});

test("uses only the environment when RUNTIME_ENV_PARAMETER_PATH is not set", async () => {
  const store = parameterStore([[{ name: "API_KEY", value: "from-store" }]]);
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: { API_KEY: "local" }, parameterStore: store });
  assert.equal(await runtimeEnv.get("API_KEY"), "local");
  assert.equal(store.calls, 0);
});

test("rejects undeclared and missing names", async () => {
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: {} });
  await assert.rejects(runtimeEnv.get("OTHER"), /Undeclared environment variable: OTHER/);
  await assert.rejects(runtimeEnv.get("API_KEY"), /Missing environment variable: API_KEY/);
});

test("rejects a path that is not /<app>/<environment>", async () => {
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: { RUNTIME_ENV_PARAMETER_PATH: "/example-app" }, parameterStore: parameterStore([[]]) });
  await assert.rejects(runtimeEnv.get("API_KEY"), /RUNTIME_ENV_PARAMETER_PATH must be/);
});

test("reads only once and retries after a failure", async () => {
  let calls = 0;
  const store: ParameterStore = {
    async getParametersByPath() {
      calls += 1;
      if (calls === 1) throw new Error("throttled");
      return { Parameters: [{ Name: `${path}/API_KEY`, Value: "from-store" }] };
    }
  };
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: { RUNTIME_ENV_PARAMETER_PATH: path }, parameterStore: store });
  await assert.rejects(runtimeEnv.get("API_KEY"), /throttled/);
  assert.equal(await runtimeEnv.get("API_KEY"), "from-store");
  assert.equal(await runtimeEnv.get("API_KEY"), "from-store");
  assert.equal(calls, 2);
});

test("requires AWS_ROLE_ARN on Vercel", async () => {
  const runtimeEnv = createRuntimeEnv(["API_KEY"], { env: { RUNTIME_ENV_PARAMETER_PATH: path, AWS_REGION: "ap-northeast-1", VERCEL: "1" } });
  await assert.rejects(runtimeEnv.get("API_KEY"), /AWS_ROLE_ARN is required/);
});
