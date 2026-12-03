# Deploy no servidor (IIS)

Mesmo modelo do Portal de XML: o **IIS** serve a pasta `public` (front + vídeos) e repassa `/api` ao **Node**, que roda como serviço do Windows (`PainelRH_MAO`, em `http://127.0.0.1:8000`). Acaba o "abrir o Git Bash e rodar `node server.js`".

```
TV → IIS (site PainelRH_MAO, pasta public\)
       ├─ /api/*, /health → http://127.0.0.1:8000 (serviço PainelRH_MAO: node server.js)
       ├─ /media/<arq>    → public\videos_mao\<arq>, servido pelo IIS (Range/206 nativo, com cache)
       └─ resto           → index.html, scripts.js, styles.css (sem cache)
```

## Pré-requisitos (os mesmos do Portal de XML)

1. Node.js LTS no PATH.
2. IIS com **URL Rewrite** e **ARR**.
3. WinSW: por padrão usa o mesmo `.exe` do serviço do Portal XML (`E:\webroot\wwwroot\portal-xml\backend\service\PceXmlPortal.exe`).
4. Projeto **fora** de `C:\Users\...` (ex.: `E:\webroot\wwwroot\PainelRH_MAO`), senão o pool do IIS não lê os arquivos.
5. Os vídeos em `E:\webroot\wwwroot\PainelRH_MAO\public\videos_mao` (a pasta não vai pro git).

## Instalação (primeira vez)

PowerShell **como administrador**:

```
cd E:\webroot\wwwroot\PainelRH_MAO
powershell -ExecutionPolicy Bypass -File .\deploy\instalar.ps1 -HostName painel_mao.pce.br
```

| Parâmetro | Padrão | Uso |
|---|---|---|
| `-HostName` | (vazio) | Nome do site. Vazio = qualquer nome na porta (conflita com outro site na 80). |
| `-Porta` | `80` | Porta do site no IIS. Sem DNS, use outra porta, ex.: `-Porta 8081`. |
| `-PortaNode` | `8000` | Porta do Node. Se mudar, troque também no `public\web.config`. |
| `-WinswExe` | `.exe` do Portal XML | Caminho do WinSW. |

Para Itu, a mesma coisa em outra pasta com `-SiteName PainelRH_ITU -Servico PainelRH_ITU -PortaNode 8001` (e o 8001 no web.config).

## Atualização

```
cd E:\webroot\wwwroot\PainelRH_MAO
git pull
powershell -ExecutionPolicy Bypass -File .\deploy\atualizar.ps1
```

Só vídeos/imagens? Copie para `public\videos_mao`. A TV atualiza sozinha.

## HTTPS

Os dois painéis usam **um certificado só**, emitido pela CA interna do domínio (`AMPCESRAD01-CA`, modelo WebServer), com os nomes `painel_mao.pce.br` e `painel_itu.pce.br`.

- Válido até **02/12/2028** (impressão digital `252A84F2098BB1E89DDC8BE1E12E5D7F46CB4F25`). Arquivos do pedido em `E:\webroot\certs`.
- Binding `https` 443 com SNI nos sites `painel_mao.pce.br` e `painel_itu.pce.br`. O `http` (80) continua ativo, sem redirecionamento.
- PCs do domínio confiam na CA: abre com cadeado. TVs não conhecem a CA: só troque a TV para `https://` se ela abrir sem aviso.
- O repasse do IIS para o Node continua em http interno (`127.0.0.1`), o que é o esperado.

**Renovar** (antes de 02/12/2028), como administrador, em qualquer um dos dois projetos:

```
powershell -ExecutionPolicy Bypass -File .\deploy\certificado.ps1
```

Ele pede um certificado novo à CA, troca nos dois sites e testa o `/health` em https.

## Problemas comuns

| Sintoma | Causa / solução |
|---|---|
| 502.3 em `/api` | Serviço parado: `Get-Service PainelRH_MAO`, `logs\PainelRH_MAO.err.log` / `.out.log`. |
| 404 em `/api` | Proxy do ARR desligado. Rode o `instalar.ps1` de novo. |
| 401/500.19 na página | Pool sem leitura na pasta, ou projeto dentro de `C:\Users`. |
| Vídeo novo demora a aparecer | SSE barrado: confira o `responseBufferLimit` do ARR = 0. O fallback de 30 s cobre. |

```
Get-Service PainelRH_MAO
Restart-Service PainelRH_MAO
Get-Content E:\webroot\wwwroot\PainelRH_MAO\logs\PainelRH_MAO.out.log -Tail 50
```

Depois de migrar, o `web.config` da raiz do projeto (proxy de tudo para o 8000) não é mais usado e pode ser apagado.
