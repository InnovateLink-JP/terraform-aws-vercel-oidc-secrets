import { runtimeEnv } from "../../../lib/env";

export async function GET(): Promise<Response> {
  const apiKey = await runtimeEnv.get("EXAMPLE_API_KEY");
  const response = await fetch("https://api.example.com/v1/status", { headers: { Authorization: `Bearer ${apiKey}` } });
  return Response.json({ upstreamStatus: response.status });
}
