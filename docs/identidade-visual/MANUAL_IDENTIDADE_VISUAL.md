# Manual de Identidade Visual — Atendimento Smart

**Status:** identidade conceitual aprovada; arquivos desta entrega são a primeira padronização técnica.
**Produto:** sistema de gerenciamento de filas e atendimento.
**Slogan oficial:** “Filas organizadas. Atendimento eficiente.”

## 1. Conceito
A marca representa pessoas conectadas por um fluxo organizado. O símbolo reúne três figuras humanas sobre uma curva ascendente, evocando atendimento, comunidade, organização e continuidade.

## 2. Assinaturas
- **Horizontal:** uso preferencial em cabeçalhos, README, apresentações e documentos.
- **Vertical:** materiais institucionais, capas e espaços compactos.
- **Ícone:** símbolo isolado em fundo Petróleo para launcher Android e favicon.

## 3. Paleta institucional

| Token | Nome | HEX | Uso |
|---|---|---|---|
| `brand.primary` | Petróleo | `#023047` | Marca, navegação, títulos e superfícies de destaque |
| `brand.secondary` | Turquesa | `#06B6D4` | Ações primárias, realces e estados ativos |
| `brand.neutral` | Cinza-azulado | `#64748B` | Texto secundário, bordas e ícones auxiliares |
| `brand.background` | Branco quente | `#F8FAFC` | Fundo padrão e superfícies claras |

## 4. Tipografia
- **Família preferencial:** Inter.
- **Alternativas:** Roboto (nativa Android) e sans-serif do sistema.
- **Pesos:** 400 regular, 500 medium, 600 semibold, 700 bold, 800 extrabold.
- Priorizar legibilidade, hierarquia clara e textos curtos em botões.

## 5. Regras de aplicação
- Preservar proporções e área de respiro; não esticar ou inclinar o símbolo.
- Não substituir as cores institucionais por tons aleatórios.
- Em fundos escuros, usar a versão clara do símbolo ou o ícone com fundo Petróleo.
- Não colocar o slogan dentro do ícone Android.
- Garantir contraste suficiente; não usar Turquesa como texto pequeno sobre Branco sem validação de contraste.
- Em telas pequenas, usar apenas o símbolo/ícone em vez da assinatura completa.

## 6. Acessibilidade e interface
- Não comunicar estados apenas por cor; combinar cor, texto e ícone.
- Estados de erro/sucesso/alerta devem manter semântica própria e não substituir as cores da marca.
- Verificar contraste WCAG antes de fixar combinações de texto e fundo em produção.

## 7. Arquivos
- `assets/brand/logo-horizontal.svg`
- `assets/brand/logo-vertical.svg`
- `assets/brand/app-icon.svg`
- `assets/brand/app-icon-512.png`
- `assets/brand/brand-board.svg`
- `assets/brand/brand-board.png`

## 8. Observação técnica
Os SVGs são editáveis e podem ser refinados por designer. A arte foi construída como vetor simples para servir de base consistente; revisar a geometria final e validar legibilidade em tamanhos reais antes de publicação comercial.
