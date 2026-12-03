<#
  Certificado https dos painéis (um certificado só para Manaus e Itu), emitido pela CA interna do domínio.
  Usado na instalação (03/12/2026) e para RENOVAR antes do vencimento (o atual vence em 02/12/2028).
  Rode como administrador no servidor (de qualquer um dos dois projetos):

    powershell -ExecutionPolicy Bypass -File .\deploy\certificado.ps1

  O que faz:
    1. Pede à CA AMPCESRAD01-CA um certificado (modelo WebServer) com os dois nomes no SAN.
    2. Instala no repositório do computador (LocalMachine\My).
    3. Cria (se faltar) o binding https 443 com SNI em cada site e aponta para o certificado novo.
    4. Testa o /health em https.
  O binding http (porta 80) não é mexido: as TVs que não confiam na CA interna seguem no http.
#>
param(
  [string[]]$Nomes = @('painel_mao.pce.br', 'painel_itu.pce.br'),
  [string]$Ca = 'AMPCESRAD01.pce.br\AMPCESRAD01-CA',
  [string]$Pasta = 'E:\webroot\certs'
)

$ErrorActionPreference = 'Stop'
Import-Module WebAdministration

function Passo($texto) { Write-Host "`n==> $texto" -ForegroundColor Cyan }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw 'Rode o PowerShell como administrador.' }

foreach ($n in $Nomes) {
  if (-not (Get-Website -Name $n)) { throw "Site $n não existe no IIS. Rode antes o deploy\instalar.ps1 do painel." }
}

New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
$data = Get-Date -Format 'yyyyMMdd'
$inf = Join-Path $Pasta "painel-rh-$data.inf"
$req = Join-Path $Pasta "painel-rh-$data.req"
$cer = Join-Path $Pasta "painel-rh-$data.cer"

# --- 1. Pedido ----------------------------------------------------------------------------------------------------
Passo "Pedindo o certificado à $Ca ($($Nomes -join ', '))"
$san = ($Nomes | ForEach-Object { "_continue_ = `"dns=$_&`"" }) -join "`r`n"
@"
[Version]
Signature="`$Windows NT`$"
[NewRequest]
Subject = "CN=$($Nomes[0])"
KeyLength = 2048
KeySpec = 1
KeyUsage = 0xA0
MachineKeySet = TRUE
Exportable = TRUE
ProviderName = "Microsoft RSA SChannel Cryptographic Provider"
RequestType = PKCS10
HashAlgorithm = sha256
FriendlyName = "Painel RH (MAO/ITU) $data"
[EnhancedKeyUsageExtension]
OID=1.3.6.1.5.5.7.3.1
[Extensions]
2.5.29.17 = "{text}"
$san
[RequestAttributes]
CertificateTemplate = WebServer
"@ | Set-Content -Path $inf -Encoding ASCII

certreq -f -q -new $inf $req
if ($LASTEXITCODE -ne 0) { throw 'certreq -new falhou.' }
certreq -f -q -submit -config $Ca $req $cer
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $cer)) {
  throw "A CA não emitiu na hora (pendente de aprovação ou erro). Veja a mensagem acima; se ficou pendente, aprove na CA e rode: certreq -retrieve -config `"$Ca`" <RequestId> `"$cer`" e depois certreq -accept `"$cer`"."
}

# --- 2. Instala ---------------------------------------------------------------------------------------------------
Passo 'Instalando no computador'
certreq -q -accept $cer
if ($LASTEXITCODE -ne 0) { throw 'certreq -accept falhou.' }
$thumb = (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $cer).Thumbprint
$cert = Get-Item "Cert:\LocalMachine\My\$thumb"
$cert | Select-Object Thumbprint, NotAfter, Issuer, DnsNameList | Format-List

# --- 3. Bindings --------------------------------------------------------------------------------------------------
Passo 'Ligando o https (443 + SNI) nos sites'
foreach ($n in $Nomes) {
  if (-not (Get-WebBinding -Name $n -Protocol https -Port 443 -HostHeader $n)) {
    New-WebBinding -Name $n -Protocol https -Port 443 -HostHeader $n -SslFlags 1
  }
  $binding = Get-WebBinding -Name $n -Protocol https -Port 443 -HostHeader $n
  # Troca o certificado do binding (na renovação ele aponta para o antigo).
  try { $binding.RemoveSslCertificate() } catch { }
  $binding.AddSslCertificate($thumb, 'My')
  Write-Host "https ok: $n"
}

# --- 4. Teste -----------------------------------------------------------------------------------------------------
Passo 'Testando'
foreach ($n in $Nomes) {
  "https://$n/health -> " + (curl.exe -s "https://$n/health")
}

Write-Host "`nPronto. Certificado válido até $($cert.NotAfter.ToString('dd/MM/yyyy')). Anote para renovar antes disso." -ForegroundColor Green
Write-Host 'O certificado antigo continua no repositório; depois de conferir, pode removê-lo em certlm.msc (Pessoal > Certificados).'
