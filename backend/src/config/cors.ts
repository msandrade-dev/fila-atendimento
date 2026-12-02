export interface CorsConfig {
  mode: 'development' | 'production';
  allowedOrigins: string[];
}

const developmentOriginPattern =
  /^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/;

export function loadCorsConfig(
  environment: NodeJS.ProcessEnv = process.env,
): CorsConfig {
  return {
    mode: environment.NODE_ENV === 'production' ? 'production' : 'development',
    allowedOrigins: parseAllowedOrigins(environment.CORS_ALLOWED_ORIGINS),
  };
}

export function createCorsOptions(config: CorsConfig) {
  return {
    origin: async (origin: string | undefined): Promise<boolean> => {
      if (origin === undefined) {
        return false;
      }

      return config.mode === 'development'
        ? developmentOriginPattern.test(origin)
        : config.allowedOrigins.includes(origin);
    },
    methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization'],
    optionsSuccessStatus: 204,
  };
}

function parseAllowedOrigins(value: string | undefined): string[] {
  if (!value?.trim()) {
    return [];
  }

  return [
    ...new Set(value.split(',').map((origin) => validateOrigin(origin.trim()))),
  ];
}

function validateOrigin(origin: string): string {
  let url: URL;
  try {
    url = new URL(origin);
  } catch {
    throw new Error('Variável de ambiente inválida: CORS_ALLOWED_ORIGINS');
  }

  if (
    (url.protocol !== 'http:' && url.protocol !== 'https:') ||
    url.origin !== origin
  ) {
    throw new Error('Variável de ambiente inválida: CORS_ALLOWED_ORIGINS');
  }

  return origin;
}
