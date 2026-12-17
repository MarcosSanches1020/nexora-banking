# ambiente-local.ps1 - sobe o NexoraBanking inteiro na maquina (card 6b242da9918bf075eaa6d907)
#
#   .\ambiente-local.ps1          bancos + Keycloak (compose), APIs (uma janela cada) e o front
#   .\ambiente-local.ps1 -Parar   derruba o compose; as janelas das APIs e do front fecham na mao
#
# Os segredos do .env.local vao so para este processo e para as janelas filhas: nada e
# gravado em arquivo nem impresso. Salvo so em ASCII: o PowerShell 5.1 quebra com acento
# em .ps1 sem BOM.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
    Justification = 'Script interativo: a saida colorida e para o Markin ler, nao para pipeline.')]
param(
    [switch]$Parar
)

# Servico novo = uma linha aqui. O banco dele entra pelo docker-compose.yml, que sobe inteiro.
$SERVICOS = @(
    @{ Nome = 'customers'; Pasta = 'nexora-customers'; Porta = 8101; Variaveis = @('CUSTOMERS_DB_USER', 'CUSTOMERS_DB_PASSWORD', 'CUSTOMERS_CPF_ENCRYPTION_KEY', 'CUSTOMERS_CPF_HASH_PEPPER') }
    @{ Nome = 'accounts'; Pasta = 'nexora-accounts'; Porta = 8102; Variaveis = @('ACCOUNTS_DB_USER', 'ACCOUNTS_DB_PASSWORD') }
)
# Igual ao java.version dos pom.xml: o maven-enforcer recusa JDK mais antigo.
$VERSAO_DO_JAVA = 25
$PASTAS_COM_JDK = @(
    (Join-Path $env:USERPROFILE '.jdks')
    (Join-Path $env:ProgramFiles 'Java')
    (Join-Path $env:ProgramFiles 'Eclipse Adoptium')
    (Join-Path $env:ProgramFiles 'Microsoft')
    (Join-Path $env:ProgramFiles 'Amazon Corretto')
)
$PASTA_DO_FRONT = 'NexoraBankingWeb'
$PORTA_DO_FRONT = 8100
$PORTA_DO_KEYCLOAK = 8180
$LIMITE_DO_COMPOSE_SEGUNDOS = 300
$LIMITE_DE_CADA_API_SEGUNDOS = 240
$INTERVALO_ENTRE_TENTATIVAS_MS = 1000
$LIMITE_DE_CADA_CONEXAO_MS = 500

# 'Continue' de proposito: no PowerShell 5.1, com 'Stop', qualquer linha que um programa
# externo escreve no stderr (o docker escreve progresso ali) vira erro fatal. A falha de
# verdade e pega pelo $LASTEXITCODE de cada passo.
$ErrorActionPreference = 'Continue'
$hub = $PSScriptRoot
$raiz = Split-Path $hub -Parent
$arquivoCompose = Join-Path $hub 'docker-compose.yml'
$arquivoDeAmbiente = Join-Path $hub '.env.local'
$pastaDoFront = Join-Path $raiz $PASTA_DO_FRONT
$relogio = [Diagnostics.Stopwatch]::StartNew()
# Rodado com .\, o script divide o processo com a sessao do Markin: o que entra aqui tem que sair.
$variaveisCarregadas = New-Object System.Collections.Generic.List[string]
$javaHomeDaSessao = $env:JAVA_HOME

function Passo([string]$texto) { Write-Host "`n=== $texto ===" -ForegroundColor Cyan }
function Falha([string]$texto) { throw $texto }

function ExigirArquivo([string]$caminho, [string]$explicacao) {
    if (-not (Test-Path -LiteralPath $caminho)) { Falha "nao achei $caminho ($explicacao)." }
}

function ExigirComando([string]$nome) {
    if (-not (Get-Command $nome -ErrorAction SilentlyContinue)) { Falha "o comando '$nome' nao esta no PATH." }
}

function ConferirLayout {
    ExigirArquivo $arquivoCompose 'o script mora ao lado do docker-compose.yml'
    ExigirArquivo $arquivoDeAmbiente 'copie o .env.example para .env.local e preencha'
    foreach ($servico in $SERVICOS) {
        ExigirArquivo (Join-Path (Join-Path $raiz $servico.Pasta) 'mvnw.cmd') "o $($servico.Nome) precisa ser pasta irma do nexora-banking"
    }
    ExigirArquivo (Join-Path $pastaDoFront 'package.json') 'o front precisa ser pasta irma do nexora-banking'
}

function SemAspas([string]$valor) {
    $entreAspas = $valor.Length -ge 2 -and ($valor[0] -eq '"' -or $valor[0] -eq "'") -and $valor[-1] -eq $valor[0]
    if ($entreAspas) { return $valor.Substring(1, $valor.Length - 2) }
    return $valor
}

function CarregarAmbiente([string]$arquivo) {
    $numeroDaLinha = 0
    foreach ($linha in Get-Content -LiteralPath $arquivo) {
        $numeroDaLinha++
        $linha = $linha.Trim()
        if ($linha -eq '' -or $linha.StartsWith('#')) { continue }
        $separador = $linha.IndexOf('=')
        if ($separador -lt 1) { Falha "a linha $numeroDaLinha do .env.local nao esta no formato NOME=valor." }
        $nome = $linha.Substring(0, $separador).Trim()
        $valor = SemAspas $linha.Substring($separador + 1).Trim()
        $variaveisCarregadas.Add($nome)
        [Environment]::SetEnvironmentVariable($nome, $valor, 'Process')
    }
}

function ExigirVariaveisDosServicos {
    foreach ($servico in $SERVICOS) {
        foreach ($nome in $servico.Variaveis) {
            if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($nome, 'Process'))) {
                Falha "falta $nome no .env.local (o $($servico.Nome) precisa dela)."
            }
        }
    }
}

# Remove-Item e nao SetEnvironmentVariable(nome, $null): no PowerShell 7 este deixa a variavel vazia, sem apagar.
function ApagarVariavel([string]$nome) {
    Remove-Item -LiteralPath "Env:$nome" -ErrorAction SilentlyContinue
}

function EsquecerAmbiente {
    foreach ($nome in $variaveisCarregadas) { ApagarVariavel $nome }
    $variaveisCarregadas.Clear()
}

function VersaoDoJdk([string]$pasta) {
    if (-not $pasta) { return $null }
    $arquivoRelease = Join-Path $pasta 'release'
    if (-not (Test-Path -LiteralPath $arquivoRelease)) { return $null }
    $linha = Select-String -LiteralPath $arquivoRelease -Pattern '^JAVA_VERSION="(\d+)' | Select-Object -First 1
    if (-not $linha) { return $null }
    return [int]$linha.Matches[0].Groups[1].Value
}

function LocalizarJdk([int]$versao, [string]$javaHomeAtual, [string[]]$pastasDeBusca) {
    if ((VersaoDoJdk $javaHomeAtual) -eq $versao) { return $javaHomeAtual }
    foreach ($pastaDeBusca in $pastasDeBusca) {
        if (-not (Test-Path -LiteralPath $pastaDeBusca)) { continue }
        foreach ($candidato in Get-ChildItem -LiteralPath $pastaDeBusca -Directory) {
            if ((VersaoDoJdk $candidato.FullName) -eq $versao) { return $candidato.FullName }
        }
    }
    Falha "nao achei JDK $versao (procurei no JAVA_HOME e em $($pastasDeBusca -join '; '))."
}

function DevolverJavaHome {
    if ($null -eq $javaHomeDaSessao) { ApagarVariavel 'JAVA_HOME' } else { $env:JAVA_HOME = $javaHomeDaSessao }
}

function PortaAberta([int]$porta) {
    $cliente = New-Object System.Net.Sockets.TcpClient
    try {
        return $cliente.ConnectAsync('127.0.0.1', $porta).Wait($LIMITE_DE_CADA_CONEXAO_MS) -and $cliente.Connected
    } catch {
        return $false
    } finally {
        $cliente.Dispose()
    }
}

function ExigirPortaLivre([int]$porta, [string]$dono) {
    if (PortaAberta $porta) {
        Falha "a porta $porta ja esta em uso. O $dono ja esta rodando ou outro processo ocupa a porta. Feche e rode de novo."
    }
}

function ExigirPortasLivres {
    foreach ($servico in $SERVICOS) { ExigirPortaLivre $servico.Porta "$($servico.Nome) (IntelliJ?)" }
    ExigirPortaLivre $PORTA_DO_FRONT 'front (npm run dev)'
}

function SubirServico($servico) {
    $titulo = "$($servico.Nome) ($($servico.Porta))"
    Start-Process powershell -WorkingDirectory (Join-Path $raiz $servico.Pasta) -ArgumentList @(
        '-NoExit', '-Command',
        "`$host.UI.RawUI.WindowTitle = '$titulo'; .\mvnw.cmd spring-boot:run"
    )
    Write-Host "${titulo}: janela aberta."
}

function EsperarServico($servico) {
    $prazo = [DateTime]::Now.AddSeconds($LIMITE_DE_CADA_API_SEGUNDOS)
    while (-not (PortaAberta $servico.Porta)) {
        if ([DateTime]::Now -gt $prazo) {
            Falha "o $($servico.Nome) nao abriu a porta $($servico.Porta) em $LIMITE_DE_CADA_API_SEGUNDOS s. Veja o erro na janela '$($servico.Nome) ($($servico.Porta))'."
        }
        Start-Sleep -Milliseconds $INTERVALO_ENTRE_TENTATIVAS_MS
    }
    Write-Host ("{0} respondendo na porta {1} ({2:N0}s)." -f $servico.Nome, $servico.Porta, $relogio.Elapsed.TotalSeconds)
}

$composeDoHub = @('compose', '-f', $arquivoCompose, '--env-file', $arquivoDeAmbiente)

function PararAmbiente {
    ExigirComando 'docker'
    ExigirArquivo $arquivoDeAmbiente 'o compose precisa dele ate para o down'
    Passo 'Parando bancos e Keycloak (docker compose down)'
    docker @composeDoHub down
    if ($LASTEXITCODE -ne 0) { Falha 'docker compose down falhou (ver acima).' }
    Write-Host "`nParado. Os dados dos bancos ficam no volume." -ForegroundColor Green
    Write-Host 'As janelas das APIs e o front (Ctrl+C) fecham na mao.' -ForegroundColor Yellow
}

function SubirAmbiente {
    ConferirLayout
    ExigirComando 'docker'
    ExigirComando 'npm'
    CarregarAmbiente $arquivoDeAmbiente
    ExigirVariaveisDosServicos
    $jdk = LocalizarJdk $VERSAO_DO_JAVA $javaHomeDaSessao $PASTAS_COM_JDK

    Passo '1/4 Docker'
    docker info *> $null
    if ($LASTEXITCODE -ne 0) { Falha 'o Docker Desktop nao esta rodando. Abra, espere ficar verde e rode de novo.' }

    Passo "2/4 Bancos e Keycloak (docker compose, espera o healthcheck por ate $LIMITE_DO_COMPOSE_SEGUNDOS s)"
    docker @composeDoHub up -d --wait --wait-timeout $LIMITE_DO_COMPOSE_SEGUNDOS
    if ($LASTEXITCODE -ne 0) { Falha 'o docker compose nao ficou healthy (ver acima). Detalhe: docker compose --env-file .env.local ps' }

    Passo "3/4 APIs (uma janela por servico, JDK $VERSAO_DO_JAVA em $jdk)"
    ExigirPortasLivres
    $env:JAVA_HOME = $jdk
    foreach ($servico in $SERVICOS) { SubirServico $servico }
    DevolverJavaHome
    foreach ($servico in $SERVICOS) { EsperarServico $servico }

    Passo "4/4 Front (Vite, porta $PORTA_DO_FRONT)"
    EsquecerAmbiente
    Write-Host ("Subiu em {0:N0}s. Abra http://localhost:{1}  (Keycloak em http://localhost:{2})" -f $relogio.Elapsed.TotalSeconds, $PORTA_DO_FRONT, $PORTA_DO_KEYCLOAK) -ForegroundColor Green
    Write-Host 'Ctrl+C aqui para o front. Para derrubar o resto: .\ambiente-local.ps1 -Parar' -ForegroundColor Yellow
    Set-Location -LiteralPath $pastaDoFront
    npm run dev
}

# O finally roda tambem no exit e no Ctrl+C: segredo nao fica na sessao e o Markin volta para a pasta dele.
Push-Location
try {
    if ($Parar) { PararAmbiente } else { SubirAmbiente }
} catch {
    Write-Host "ERRO: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
} finally {
    EsquecerAmbiente
    DevolverJavaHome
    Pop-Location
}
