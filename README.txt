GUSTAVO XTREAMING — Projeto iOS
================================

Este projeto foi reconstruído a partir do comportamento e dos dados de configuração encontrados no APK Android fornecido.

Configuração extraída do APK:
- Base do painel: https://mundofiaspo.com/VU/a/
- Ativação: https://mundofiaspo.com/VU/a/getappuserFzStore.php
- Protocolos encontrados: Xtream Codes API, M3U/M3U8 e Stalker Portal
- Módulos encontrados: Live TV, Filmes/VOD, Séries, episódios, EPG, Catch-up, pesquisa, controle parental, favoritos/histórico, retomada, áudio/legendas e player.

O iOS bloqueia acesso ao MAC físico. Por isso o projeto cria um MAC virtual estável e persistente por instalação, exibe esse código ao usuário e o envia ao mesmo endpoint de ativação.

Para gerar um IPA real é obrigatório compilar com o SDK oficial do iPhone (Xcode em macOS). Uma build sem assinatura pode então ser empacotada como IPA e assinada no ESign.

Observação de compatibilidade do backend:
O código de ativação foi implementado de forma tolerante a diferentes respostas JSON e envia mac_address, device_id, app_device_id, app_name e platform. Caso o PHP espere nomes de campos diferentes, ajuste ActivationService.swift conforme o contrato exato do endpoint.
