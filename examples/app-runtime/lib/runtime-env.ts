import { GetParametersByPathCommand, SSMClient } from "@aws-sdk/client-ssm";
import { awsCredentialsProvider } from "@vercel/oidc-aws-credentials-provider";

type Environment = Record<string, string | undefined>;

type ParameterPage = { Parameters?: { Name?: string; Value?: string }[]; NextToken?: string };

export type ParameterStore = {
  getParametersByPath(input: { Path: string; WithDecryption: boolean; Recursive: boolean; NextToken?: string }): Promise<ParameterPage>;
};

export type RuntimeEnvOptions = {
  env?: Environment;
  parameterStore?: ParameterStore;
};

const parameterPathPattern = /^\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+$/;

/** Vercel 上で AWS_ROLE_ARN があれば OIDC の認証情報で、それ以外は AWS SDK の既定の認証で読む。 */
function createParameterStore(env: Environment): ParameterStore {
  if (!env.AWS_REGION) throw new Error("AWS_REGION is required when RUNTIME_ENV_PARAMETER_PATH is set");
  if (env.VERCEL === "1" && !env.AWS_ROLE_ARN) throw new Error("AWS_ROLE_ARN is required on Vercel when RUNTIME_ENV_PARAMETER_PATH is set");
  const credentials = env.VERCEL === "1" && env.AWS_ROLE_ARN ? awsCredentialsProvider({ roleArn: env.AWS_ROLE_ARN }) : undefined;
  const client = new SSMClient({ region: env.AWS_REGION, credentials });
  return { getParametersByPath: (input) => client.send(new GetParametersByPathCommand(input)) };
}

async function readParameters(store: ParameterStore, path: string): Promise<Map<string, string>> {
  const values = new Map<string, string>();
  let nextToken: string | undefined;
  do {
    const page = await store.getParametersByPath({ Path: path, WithDecryption: true, Recursive: false, NextToken: nextToken });
    for (const { Name, Value } of page.Parameters ?? []) {
      if (Name?.startsWith(`${path}/`) && Value !== undefined) values.set(Name.slice(path.length + 1), Value);
    }
    nextToken = page.NextToken;
  } while (nextToken);
  return values;
}

/**
 * RUNTIME_ENV_PARAMETER_PATH があれば、その直下の parameter のうち names にあり env に値のない名前だけを env に設定する。
 * RUNTIME_ENV_PARAMETER_PATH がなければ何もしない。
 */
async function applyRuntimeEnv(names: ReadonlySet<string>, env: Environment, parameterStore: ParameterStore | undefined): Promise<void> {
  const path = env.RUNTIME_ENV_PARAMETER_PATH;
  if (!path) return;
  if (!parameterPathPattern.test(path)) throw new Error("RUNTIME_ENV_PARAMETER_PATH must be /<app>/<environment>");
  const values = await readParameters(parameterStore ?? createParameterStore(env), path);
  for (const [name, value] of values) {
    if (names.has(name) && !env[name]) env[name] = value;
  }
}

/** names の環境変数を返す get を作る。最初の呼び出しで 1 回だけ Parameter Store を読み、失敗した場合は次の呼び出しで読み直す。 */
export function createRuntimeEnv(names: readonly string[], { env = process.env, parameterStore }: RuntimeEnvOptions = {}) {
  const declared = new Set(names);
  let loading: Promise<void> | undefined;
  const load = (): Promise<void> => {
    loading ??= applyRuntimeEnv(declared, env, parameterStore).catch((error: unknown) => {
      loading = undefined;
      throw error;
    });
    return loading;
  };
  const get = async (name: string): Promise<string> => {
    if (!declared.has(name)) throw new Error(`Undeclared environment variable: ${name}`);
    await load();
    const value = env[name];
    if (!value) throw new Error(`Missing environment variable: ${name}`);
    return value;
  };
  return { get };
}
