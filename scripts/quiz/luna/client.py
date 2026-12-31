"""Project-scoped credentials. Do not use proxy providers or retry billable POSTs."""
import os
from dotenv import dotenv_values
import httpx
from openai import OpenAI, APIError
from plan import ROOT, MODEL


def client():
    key = dotenv_values(ROOT / ".env.local", interpolate=False).get("OPENAI_API_KEY") or os.getenv("OPENAI_API_KEY")
    if not key:
        raise SystemExit("Missing OPENAI_API_KEY")
    return OpenAI(api_key=key, base_url="https://api.openai.com/v1", max_retries=0,
                  http_client=httpx.Client(follow_redirects=False, timeout=180))


if __name__ == "__main__":
    try:
        print(client().models.retrieve(MODEL).id)
    except APIError as e:
        print(type(e).__name__, getattr(e,"status_code",None), e.code)
