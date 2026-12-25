// Official 1.0.1 / 1.0.2 / 1.0.4, the local five-stage build (f627082) and the upstream user API adapter.
// The local 1.0.4 relationship build (207de62) predates scoped memory.
// The first local scoped memory build (5fedc64) predates purpose-based routing.
// The local purpose-based routing build (4175fd0) predates event recall.
// Also recognize official 1.0.5 / 1.0.6 and the local event recall build (2eb515f).
// The event-recall profile (75b11a2) predates verified promise settlements.
// The local promise profile (9646ff3) predates independent deadline reminders.
// The local deadline build (37647d2) predates verified promise recipients.
// The local admission build (d22a9e8) predates checking delivery separately from assent.
// Also cover unchanged memory and chat modules in 1.0.6 and local builds d22a9e8, 9922fcf and 3782af2.
// Recognize the previous local recall build (4336e44) without replacing hand-edited scripts.
// Cover the pre-audit profile (9a5b97e) and the original extraction prompt in d1e74ef.
// Include the integrated profile (dcd05ae) and life builds through f25a5de on either line ending.
// Also recognize unmodified persona and dialogue files from b5f6a34.
// Include the local c594c45 profile when retiring the attachment preferences.
// Recognize unchanged PR #13 files (05a312a) before optional event annotations.
// PR #12 (da40c14) predates the desktop guidance for uncertain recollections.
// Unmodified PR #13 and developer, chat, life and recall snapshots before integration.
// SHA-256 of their UTF-8 source with LF line endings.
const legacyPluginHashes = <String, Set<String>>{
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/settings.js': {
    'e3db882aa93f5fc8674b9e4be7c5c32025ba55f05a7e357161787287f4894834',
  },
  'node_modules/@ondra/cordis-plugin-ondra-asr/lib/cloud.js': {
    '26a981119b8358067e2e12df62942b585aa0534ff522dbf5496f25d1e1e24676',
    '985d2131b22ca266ffe207a12f120bf0cccc174cd6d59daf21edd294b1b9116a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-asr/lib/index.js': {
    '4686c4ccad59c45fed27c2e48529ce00c1b87acf74ec2f34b32b113133c233e2',
  },
  'node_modules/@ondra/cordis-plugin-ondra-asr/lib/service.js': {
    'b2dfa31bc9f88f3e4cc01d9acee93bfeeed17834c7cffbd08e9d35fff59c02a0',
    'bb4a4935402f29d8ffe52d7c1dc1cf931fbe1611d48d2a27c33433d2f75b168e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-asr/lib/transport.js': {
    'f3bd32a934a3de57d41e92c7bcbafacf57f0a67dee28de3a88fa5aa20baa5c7c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-boot-settle/lib/index.js': {
    '21fcf96512c9d35dde523e9b613818bef69f440bde0839d42e27d375557ee0a0',
    'd08c556d7b25479973d2667f02e269d7d30c166d6f92fde2e29d316df9de500d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-core/lib/event.js': {
    '8fbddabcc6de28c6f6849d6b582a60399edd38fceddf6fb450ea1befb8eb3410',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-core/lib/service.js': {
    '6d298c40b09a982ce9127123bc8f858252a1ddad34b9e1a5f499f2353ca4174a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-dingtalk/lib/index.js': {
    '97c93f927433c02535a2ea6aa7915ce7cfb007cff1ecd43e09048d569cb1558a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-feishu/lib/index.js': {
    '40d72c367797bc91d465dfd10ec0633abc7554bcee9c5ccf32aef72b592dfa08',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-qq/lib/index.js': {
    '3d688b00d06fe3a63012c46d5c6bb0deb22e434d69ffada628d6d05662b12749',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-wechat-claw/lib/index.js': {
    '0b7257cace78125371e4f364dd3606073a4068def7fe0437d20885649100ef9f',
  },
  'node_modules/@ondra/cordis-plugin-ondra-bot-wecom/lib/index.js': {
    '0ba47de8df201f4f8968a1d4562138247eedd701e281560a693b0d654e7e70fa',
  },
  'node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/index.js': {
    '19956cf55c737b0c96d1bfd47b6c23371be803bc8edc59284518cc2c3947ff83',
    '1e50ad1a6b2a68c91fa25da832cfa086bf6f0d1488f32523306da0ebd8d3b26e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/service.js': {
    '350b53b561d5e38e4434a342a52574c23e0c8ac63730977763174e96451c467f',
    'f50527579af1b934cd0fdf55b0375676b4e63fa44cb56e2e14dbb87bdcc17750',
  },
  'node_modules/@ondra/cordis-plugin-ondra-emotion-express/lib/index.js': {
    '4997b84d03b80c69ac040b2c36ba50c605c158254557901b422f3978be41f045',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/index.js': {
    '1dcee1e8c56c7ba73619bb09c6097580c328c708b9d10dcd861bcf9bfc612e17',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/progress.js': {
    '2e2cb4160db9a7658773be28dad1897961d4803c899016c5fa464be79ed60687',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/service.js': {
    '043fbd91dfe24f5bebd520f4369bb1c4168596df7545075a13595f1c9cde356a',
    '585fe80b6bc96b48f97448f656b9206b65999071b32300377e70581e03c99ef7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/store.js': {
    'db5d2a19e2d3afd6f0eb4f4596ce8f69f7af8ac4bed3a061027e08d6fa7fc575',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/types.js': {
    'ab33b806da2f2cb377a966ca79f25e2af7e164a214a47e723f8500b1b5f1d467',
  },
  'node_modules/@ondra/cordis-plugin-ondra-forget-right/lib/service.js': {
    '2f6d59fb7cd5243eda52d9c72a717601a74ade4e9a17a263fc590385f96e5aec',
    '3ed0d03e5c281e801c177ba5f006a31980bed5427831d2a428d7e433f6cf9e7e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-install-doctor/lib/index.js': {
    'b9471a64ef100e59817212c01d378de818f64f3a85b68db3206883e7a99a8e70',
  },
  'node_modules/@ondra/cordis-plugin-ondra-install-doctor/lib/source.js': {
    '23347fdeb4ef3103f6984531fea26b31cf5b14de147ad49922d59781b151b4c1',
    '81aea2dfc0209cf11f66d8b7b2c8d62cd564f1d965d4795ee00b01866cb50f10',
  },
  'node_modules/@ondra/cordis-plugin-ondra-lexicon/lib/index.js': {
    'b31a039ee694c6808c5446793a06f6a15367932759949282694538f88c34d0c2',
  },
  'node_modules/@ondra/cordis-plugin-ondra-lexicon/lib/service.js': {
    'b4a89d24b03069b8badf44863fd3479957c0c6ec88781073204f65b54a439ad9',
  },
  'node_modules/@ondra/cordis-plugin-ondra-lexicon/lib/shape.js': {
    '0eb53abb5bb4356ab8f040eac35c8df355dfc24c5ff511cd1f20dc88f0592fa6',
    'c45aeaf121160bddad85ac50fa89ed67e540af1b4411965558c9a0ba742ecc6d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-live/lib/branches/lunar-js.js': {
    '9f5c80479066b3132cf6b8fe31cefdc51b499014a515d3e1ff09289021fb3fee',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie/lib/user-api.js': {
    '96b1eb342acc1682ac5c98897931f46b5977f6910110e902b26d94f34198c985',
    '55c9632769a5e1eee3abaf81d82d28185669089f5e94f01aae97b70e403da7fd',
    '56f7ec35b70d7c6307339b50fa40996bbc00b973474fc7e9577dbb65f2d7dcb1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie-llamacpp/lib/index.js': {
    '2d431e609420b8fe6a678ae1d45672196dc6dbf7a48146e565aef8daad94e5ac',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie-llamacpp/lib/service.js': {
    '70afda96c52e0f4d2afa84ed3361d8ad11f34e6a789e867eb2de95c7f2d848de',
    '56df7dfea83e48b1f113f4b237950fbeeb8f46f20a2c9dd672f6ac28f3dd9614',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie-llamacpp/lib/settings.js': {
    '8d5ef729fec47d2a602bfcd0a180cd3c063dc1a9e595522c1c456216cd410f04',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie/lib/index.js': {
    'aea03c7b67652f6a2ec26368b1ec9777198518e76a49835f017eaf81abac2bbb',
    '6752a930a938661bf5c35d20ffb951e266da927e21e84ab715e63cea6a5837d7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie/lib/service.js': {
    '7cb53bc54382de0e9c4fafe709e90b2ebdf026dfdf3e5495770bbf87c847c2a2',
    '80008bc79cc4f5d10aa2942a62e9df618ce328ddfce6a632a2b5fcbf0556c427',
    'ce12e3c528436d855c954b9df972299c6a58c1bb0c227aec46709773eeef5f8b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/fts.js': {
    '7b1db0c69e5b949dab6b2051b4e932c310d9dc0982aced162ce2415197f2d1c0',
    '45a25efc8059748a2722a8c9e1fb63d9769fa8d375b759b7f2fbd4e4b875bd32',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/index.js': {
    '3c33a86e370fd7c3f3640bfd4087d70e2917eedfeb0e1d4ba15885282f210929',
    '6e87ef45f516ef8844d4e24418ab9b8ca659f8a57a23e03595bc70bd60f5856c',
    '6f9147f492365234e4fe765376347890d5b5bef1f18bf7c7e79733fb5b329e5e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js': {
    '76f3206d40957a52c37e6f6fd37dc50828c53982794f9cdcf7097e1b62121522',
    '158724a77ada881da2934b83c5d5423fe316be85b470dc4994982acf179f34fb',
    '4b96d920f519b1048e59184971d1d1f6561bb428acd83d6ac950bd1657fb33cd',
    'c7baf792d4802a34713f41af7aa2b4e38f46956294d43ec10055941de28ee8d3',
    '828f6e348ceebf1423d2177bce02e6405ebb44e486d92120caccaea315061dba',
    'e4e3bf775a73968a8e085bbb644c4b8993319a834cd5882d963ad67c9326c871',
    '35a0bc5dd8e6cea282f1f91296387e19bbca0f0c49e03e2a22b179facca980d3',
    '8246310289a73d7e599b794476b1cb4fed87d89a24c60272293e1dd211df0f9b',
    '5f0b98b9e068c62eea9eabce1c082bf4a6f6571aab1d12c9a6fe1e3a2567cd2f',
    '17e31449143c2353b13390747e3dc4621e3ee19b9a81bedebd41d2c4f2695a57',
    '0aa0d4e6624eac3dc8b50d89c092227d968af02ceb43a5bcb995364259a2751b',
    '6d036f1e42e3c17c41056ca9d50b711f8e853479394016afa51f238f4e8356f3',
    'd7d682c5d4d5194b9bf1c418cca5662a1a33c22c1c7c36a959118934a7e6a5ec',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/schema.js': {
    '298695e032c3a38ab3e1b6aeaf2e2dbfd7d72d03d0288159e61a3cdde930e1cc',
    '7c264953d6ca515c7ff3d701e1662269525302b5b22d2164f9fe9f98eb03d2f2',
    '90e7da2876d25c0902a2318d362271fa78e8c29fa7294fa8944d8b0283c599a6',
    '5c1b6e1cd9d07484a969f2af16c1f1725232bede607c22a361ca73f15498a6e0',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/parse.js': {
    '7923ee05057a7eb10000be46ccbe1e3802c215fbd168d5370adfc8128cbe88a2',
    '1843b8bfe3966291979dc0067625ab4c69f4731de64def5bd2e494123a688af6',
    '6a796efad59de7e96b70c2df1f4d7f0eea465274af9fe7e3d5e70da3dadb3003',
    '3654abd8b3f28bbc06bfc3fab1a736dd6894772520b5e10b1fe8919a4f4a3791',
    '90937c4b5a03e7a0ad0e9b426ef4d6c3807831445f8fc1b0b4aaf8be12485118',
    'a04c59ddb9566eee6c55ec257a8cfd02873f534c16f0fe0b2b727495b31e38ab',
    '3c52aff7f51e91760a4f252136cff110949348b39764cf073f28a2058417614b',
    'ad7dcb3dcdb5158aa41829ca29e716f6c302e8249184b4799e27521bfd259958',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/prompt.js': {
    '0ca40bbd93fb939d2acf4725dcac9cd85e120d30894e47850ab466b751a83bb3',
    '2128dd19f484379e9917b1da9747c10148a8479f58f268e7eb1553069b811fe3',
    '6b18eeec497fd070688f0a6d2c9ab5bb891efa93bf7ab87ce292533112cc88d9',
    '7f9175ee58a1f1de975a4ea1fe57b018fc1e042bde7ad1a3262c31061fd6bd01',
    '9cbd646fd159757a7f961b6d41e1d386c2788f9f87ba9634ea87b1b04123d59e',
    '2e359573514aedf0405f6c6c32bbca3fe5b9691060e5276fe6c22aa53b034c77',
    'a3262e6014d12493fbe4a6d149721c2061921a66865837e2adf24cff99558229',
    '8a902ca973c5fd49f63dff6ab9418ad3a8ad4f148bd54022e8121117aa860dff',
    '831ffec12203e540122eb049b4bc91bae725bb82b5e8a486437db1c0f740457a',
    '416734347a94be5aa231af8072704f025f015e7ef2ae531fcc86167c854db09b',
    '1bca920ed25e8d9eba2cf605ab36d894db765678d81bf6c78dd7a64e9c22266a',
    'd93ccd83a1bb9d11c9a8ffc77c1ba6b0e043bc7da8d0d96a439391baff471b8b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/service.js': {
    '201482688c1901306e14201d6e9237b8d1114be66d20fdf789ca69d728535859',
    'eba0045ea8347041ed4d241441a49ce4010967a27e012f1cc09b7cbb4f927ed1',
    'ece04848e485a2811a838fa52bb5cc592b7419f6e796c5e97006e6cd7ee52ae8',
    'd16b8d96aaaf97bd095e9d56c07bd71ba3c0aba8673201aadca837be290acbd5',
    '74ec37bd9f96168044ca7c266b79d022e77f96fc4287b39e2e74b34b793a8a26',
    '92ea501744c8bc99e3f20800e5f54e77f8372ddcc160c773739a0b2762b68a69',
    '0b77bcab7e93df485e5f14919760d01331572c1a090c309ee04c905f210a74f4',
    '41e142f5024d37ae72ae3f9745d4d349a05d17cf3a6fe1a20fc7071810e23215',
    '47c18c1f599b6a555d3cb8275e35d723454327c34ed37ecbc858b30cffe9948b',
    '04f70a66e7c35ddf3f4d7dbfdd1dfdc266498bea593ae08b3aff14e37f9e3327',
    '3b66b1a3953026b118a9f2e204db8e30a048544710a719a6116358c116745c4f',
    '3c734fbb02171d1b10908bb8b0228a28497acf51437647b8ea5a450870b6d58a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/verify.js': {
    '9f56be404ee61111a5eee3e8ed924e2eda87e42d4ffd1f5f4e73767f62b5bf71',
    'd0d86fa62495665ccc905126e0d5f728355c2a08ed9d11d8c1fd8999000e02b3',
    '0793b7a6d120d5815f6e2505ff54c0b9c2ca844d39026261e64a343e55cb82f2',
    'f900abff0ef0ab74a1d898cd41bfc4048f411719987df8850848e8043f5d0050',
    '93b0001f0f6c3bbda1d11b19b511af3ab1e287faa88857fadea3196f8736e4d2',
    '2e662d5a5b7417811a0497ef580eaa3d06182d7ea08eb3e709f2184b9a78d555',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-intake/lib/index.js': {
    '6c2a9776110fddf2829b01b74649c54ea664932bf10f5be95d2bd0cc0b9d6d38',
    '997bea4ee3c0d33704dbe27379333937bec905345773030c4c54164182275682',
    '89d020de66027aba08824d84b4edcc6ab4d3fe355bb8fa23ac47d4d4d913eaa9',
    '468d3ebc743f3ad5861305eb1f2b5334ef9e5f242725dcd6b5eccdfddf6bfbbd',
    '1d858f36b0af7d32afe3600ad16a5b7d6cfcc67b1b3dfaeb49e230d5c901fbe7',
    'fb85eb4cbe14c79f3fc00f261845ef42ac759ee614ebfe646de9a5eb7f9a0ccb',
    'd2df175ec0e8e9f83a93b68be02275fb4d6c6873412cdbaaba62e756e4df0077',
    '7988d123bdff91a2d23f4c1dad96f72e43a959694b8c1743665b191015338ce0',
    '0a6c9aeb80e4186422f084b314b5f58b50da8df20ae24a40ce6ad92b77128bba',
    '51a6c41a3d0141e76d326bce96ee2905da52f88b69bc0bff889fe84124256b90',
    '95f0ae22fa34a78b800aaf79ed8092479ecdd8acf18ee64241e21ff7a89e8824',
    '3815823fd58a2b0cdd6b55e442d9be5bf8d651e96a0e189e76c3913d5c4abb7e',
    'f495646465f041f9185ab7fbd64e7c3ef2e5cf34b1b84576bbff2c908606f41d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/service.js': {
    'fe5a8c85ee9a5d8ebf77426e208b1618c7f45fb3a9b8041d3cffb4e26b13417e',
    'c289c0ce285285c31af226a8b667fd4ea195af7ec0cefbde97e65f44750d3ca0',
    'c716374a599e0637dd328704793f34e743ff9c202bdbebd465d3e3a6e26cc163',
    '2bd8b9e6c92efdad6424919ff968bd9eca1395169408eb0e7d0d0504f11b023b',
    'dd398a4b9966065f62b4a992bf3815ab5fb9a5d6e27bd4d0f0eb0bdc617d61d8',
    '5cd0489c6ce69005e1df2821bbd09dfa7dea017e764b7d6c1ddd507593109ff9',
    '5bdcde207aba9c95005d62285908f82d5e161cb010368eab2e06873db38df54f',
    'ac6a8ad9eda4903394eb0398ede8ecd4bf1994a78122dde72d35233dfd22ba48',
    '52810fb4334914d3ea947b38e5bf3d47e53b5a4c157beed00ae409bcdd9714c0',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/explain_tool.js': {
    '0094740e3de35ba6f761f9b04877caaa22cfb9522f1ecaa8cbd3c966f26d1372',
    '22a0430418cb4f1a6a6b19337cc3f96d90bb06aae8a2ba2e4c036e513cdda450',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-assemble/lib/index.js': {
    'c3ce066ee4cbc53155301222a1481e9ba682e41b248686b35c102af2bb0253be',
    '096451a0f583da5203af86bac5f98325c99b0b20c6c029e8708dabda36dd9c52',
    '6e9b61754de90b055906780bbd46d8d816d427e6ec0e71ed043fb6bb23697072',
  },
  'node_modules/@ondra/cordis-plugin-ondra-privacy/lib/egress.js': {
    '5957dd99a4a748f9cf0f9d134f3e80dda7354de709ad62918bf917d6ca44cee7',
    '6ba87eb23673cdd8c216d2274bcb1d5acb95ac7ffa99b9afac60434e394049f4',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-gate/lib/service.js': {
    '1f66f0acc64b54c94bc3237d6947ceb27eee8c007d0cfe28d1e7adbffefcc06c',
    'c0bc6d48dbc9a5aae84b7630225c04e7e27588b0d196fcde3d2b89a866215ef7',
    '38b1761028a8514ad130c19dd987b40926c226eab58df6bbd834ceb34dd61441',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/index.js': {
    '7d203d00dd9106066aab5654d44b8b03059cbf51234f521f0f6c56604c41d5f0',
    'fa4c80b41443b49dbe361b1b08385086dd543b12ad778b78a6dd482cb6a5811e',
    '20a29becc443a8daa42a97e32f092f4c7c22b3892579cb9e68fb6b86eec49da7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-startup-check/lib/checks.js': {
    'c8ad3ef8f65eb8c96c5485244070e40a744e9906ccda3a5b3a500f41cbbb64d2',
  },
  'node_modules/@ondra/cordis-plugin-ondra-startup-check/lib/index.js': {
    'ab3fc7088124d4cf2c0c2edb22e5b5b16c0155d721660880780cde2be41ad5c2',
    'ed43c759b0fdf7ae397c5fb32b4bf90d70961f14de5a9461a6c315ebfb4b8625',
  },
  'node_modules/@ondra/cordis-plugin-ondra-startup-check/lib/service.js': {
    '6af93b0add326e252d4cdf80a1db16d19e4e8636d031188dfa5184beac66d342',
    'ffcba61bed7c8d2dba20172f78e56f955a896930d6e0e0949133c4e032abc517',
  },
  'node_modules/@ondra/cordis-plugin-ondra-startup-check/lib/source.js': {
    'a6d08b20e9ecccfdbf6ceea4ca8e7972014a9372c7008e9af548aef34b95efe3',
  },
  'node_modules/@ondra/cordis-plugin-ondra-store-json/lib/index.js': {
    '773b3415a45b0c9d2a0ac4170a647ebf974b993a8d8fe9ef7706298a8a64c169',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie/package.json': {
    'c858e17d9e526d0bf01694ab79a44a642121e5cb6e8efdddc8b1ac6e6c407044',
  },
  'node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/desktop_turn.js': {
    'e769a28e4feb49d42d09d5e1f9d1f16b2e13251c19be9ee4197d12f8ba3d7f0a',
    'b95da220f60e704c0e2b2329445b3246fb38270252a10beef9bdf61e45168dee',
    'd6f4b630d282b3e91b97655273056571789b550697f3575c649500e9882c5a62',
    '0503cf791eb5c67b0a8cf22d263817ad0e5fadf3f0668596127a8ee183bd289b',
    '8596e7ecef52d3bd2717b7afa2b1ea198e0f9bf41ed155fa46e0a6ad0df79834',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/index.js': {
    '76a336e497c7d91f41ce84bd5ce9e75a6fd08a340a5df7f13ecabafc1fdeabe0',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/passes.js': {
    'e3b72446fd21c5112eb1b431ce410bd577ae06ce64f90f2c53046bc366ed600e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/service.js': {
    '1c7b5b5712e3109a3f8d4df4731ca3de7d7e27ae07042672fbad1b3ec511c72d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/settings.js': {
    '5e642c8be6c0ace290b80a7f093f84e2a388956661eb548d8aebdd992c23dcb3',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/text.js': {
    '5294638836d634def10d0332c86520f0bf8395cf0fd3459ab0aab77d6e95e60b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/types.js': {
    'd0d12ef2a266aea3857701cf7e7e519fac3166f045ab5b8254865bf51dfe548f',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/package.json': {
    '52abad7fedb7cb2dde05251b54d88ee37eaea91498eaaf804faa6f0d852fc598',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/desktop.js': {
    'c019ed3c67296542f242a132dbc159239993e091368d6caad2cf36b90891632d',
    '96256ee55029f6a8d316dc1f1f23f14ac8f114d5b5b71cabafaea83904331ffd',
    '43240a9db9fc11d069d3b2036c4dc269fa3b965d953b857447ab1ea51cc6bba0',
    'e525dd78000498eca09a43492a335815d26a054043bcf9b364544467da2af2e3',
    '54145950a7baab9616f0ac2a898c5cd34fddccbee7b5d8ec0bc5bd2f3ed56f95',
    'e895e72e1430afb47f48754190de2d1551c6dde37749731fa78ddbf2dc2f3942',
    '2afbe6ab3847b5c7d17e38dca6c741a5b70faed950e746f57b18c401c201b081',
    '5c3561cb8d4870c4fcaaad4409df2e53c87e72660594232d98b889ac2f19d8b7',
    '77d6f36e1df9e2aec57d6bc4564a3402b9d031d8cc90658a1ed45593f148356d',
    '441fff5b5e479e3c01dc9dd31fb485f45c35f5e0cfceb7cff20721b237cf516f',
    '1f48f914fbf43a16893c2c45f3b3ed1c74b050957b5bd68231ac4e037c3afe9c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/life-share.js': {
    '051b7a8abc450a602a5e44043c6bfb6e8914dc075823505ee0578fcb152d9abb',
    'ff49fbec1a755cce95bd4f2dbe7f58bab334af7e7278c1457477132caccea29b',
    '5e03bdc642849c0b7d1bb778be35e7cd3012ed5064c24faaa5ff12c99aeab1ab',
    '48517db34874ed3d52a36272594896618e6f87d9ccb0c4e7e8d3769325a4da4b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/package.json': {
    '81cec501c8f162180e8e0f427032e7c0efce3886fe432a76e98f89ea364afdac',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/index.js': {
    'd58366a8d95eba714b4e01ba8c75234ec0b29471dc28d3c424b4236fbf9e2efc',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/service.js': {
    'c71245e5c1b757601220ecb71594abf7577dc57f4bc86fbb278c4fb063b0759b',
    '76516afd0db4f5e088f25a31ac1d5cb9e5fa1316b9261e941530ca68c5f8efda',
    '09ff820d4cc0cba3478de723bae07f1889234a0dd8cb4f74241f9b0d64f7d6aa',
    'f812a8cbad97a77649eb9585db6be791c704a65f85532ad7966feecc3704d819',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/progress.js': {
    'a028e30a01745473a50c892774723c58a5b3ca706c0a19e6c6c4e5ef243d1a00',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/settings.js': {
    'd75e73ce8bb9d3df7feb60cfba99018c1d9e75410ec39afdbc35080bd6b860e0',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/storage.js': {
    '33a7660e9142c22c84572fcf8568204c9a352e217e105c793326df93ae28e68a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/types.js': {
    '684ba8d00b54200d9effef1457c11f69c3afa6b53d76285db8c72e9d16fc85bd',
    'c2409328cfcd4af88a1ccf01914dafd8e327984bd22f4147ecc6ed862ea5ef44',
    '2111198ab044791dba70825b2215bb6f1b190e26df678788f0d96b64e15ea351',
  },
  'node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/service.js': {
    'cf20179ef5f7de974be4c8293e64a1398e4531ad668ea8434d281d1532a3d247',
    '420df9e144b59fbad0fe4134280457a6ca054b5e166e74466d554f9447a71fdc',
    '0255dfcecbd516d0faac11289b76f3439a66858b8e0626d57ac86770ec3bcb52',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-assemble/lib/sections.js': {
    'c7aec9641a12bf88f4e2107bcaed79062028c2efc8851bf51de25e54a36e357a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-assemble/lib/service.js': {
    'eaf75afcf0483842f8fa4b78341c331e7c2454a95505fe077d0d9f6e864742a8',
    'a66945a0ff0f6a1ce8ebee019a7c17a54bc59e51872c1f4a4c587cea04997889',
    '74622405d352ba0ca05c9d7a82dd010cf601efd034ce862b80c53167e34441e9',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/index.js': {
    '7ad591b92982fff8d53c539987d795a04766f4b0c06e92457a2e197aa255c679',
    '6e74b360138435c7691ac3721d47263c2b8a6026173554ad5f2ebabdbeaad74c',
    '58f2d26d4a5f6dea1b20d0d859c948a4a487f8f004b3ba6a6c9372a24c6eff47',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/kernel.js': {
    '517ef1ecc40c430b4ddceecf51a46a66958e285afa57ce79f3fb07efd4618d5e',
    '308ebbbbf89f41359b17d25763a6859d67553638817b04c103058b6b4ad0653c',
    '304e7163d433de35fd229324aad3f374f24ba07c38b6c32c792926d97513bf74',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/service.js': {
    'b7f062eecf21cb4f2a049f5e3100f0c98612e8dabce4f30a9dac18f5d7e01cb6',
    '664d922cee4205efca84cb3f909343bdffe59e88952b0fadf0ddc0fe39675082',
    'e4021c7dbf426ff2e899a4fd4fd37f8bb8817d4fd6c260e5f1a0946a0800d8c7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/settings.js': {
    '1248bb1e957fb759e6c6ef36e00fbbfe7ca861eaf0435e38827c77265422c1ac',
    '996a347e13ae8ea7131643db0801d3205800d67506f519e80ca5b97e0b241f0d',
    '6857bbd6293742e7bc5e80a4142b279ec79737d379ea25cc74c0a735f5305c21',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/slots.js': {
    '4a90534c54701c0551cf3a2cc2d8a5e79155b2cd337fba729344fafe75fef68d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/types.js': {
    'abf0175b247c854efd28ec9fdeaade4b89262f06f030016ba4099ac114c1fa49',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/variants.js': {
    '42a0e72cb97df78bdfbc72c7aede01d58aadfd7f41c0cc02755cfa4ab6b62817',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-vars/lib/service.js': {
    '4e680345d7e8bf1c403830ca162b441450fddd3b139a37a721b97cd3e71dfb25',
  },
  'node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/settings.js': {
    'c279625ed59b6bd859a377379fc835113700359b4cefeb80b5ef767d75c9bf86',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/types.js': {
    '80dba858be9a22fc4dd05be6acb16241294473c410944ecebd0928165c425afe',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/agent-stream.js': {
    'ed8f6f84ff92c29f17c5019ccc523a455528631b7c5d2d981afe7799379dade9',
    'b4673d6345808aaa12162db3743d02102d62287dd1ac3cd9cfcd4ac45d83cee7',
    '3d1a365df712f7af6250b89d5a25cdb60fa9e4549e5deefb75b1e029dbdd7d3a',
    'e34a12d7f12ebf60fdc838c8a50392267c5aa5d4ef2f262e2a9b3990601b1291',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/review.js': {
    'a5dcfb825cde244adf32c693d236ba747a5135b72d8f5b22e3f0824568d706e7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-oral/lib/settings.js': {
    '27daaff95a7648fd3cfa440f6e6bcd4afbed2c4cf3879fc9c726b474af47ac44',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-vars/lib/settings.js': {
    'b401d700245e6540fd393a2f9b7f941de0e76685ea41af525ee6c68974dceedb',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/lib/persona_text_tool.js': {
    'a3d5d4cabc70f4fb3db77942a4dc3f311e2268776f35c90e89823a6e60b0fb20',
  },
  'node_modules/@ondra/cordis-plugin-ondra-drive-gap/lib/index.js': {
    '289cbc4687eb73874e26151eddedb3219448a7975ebbdacabbd3c012361dea52',
  },
  'node_modules/@ondra/cordis-plugin-ondra-drive-gap/lib/service.js': {
    'b153af1c5368cea47eabce56582d20f1919f3307b1ebfbd6d3dc15f1d461fc33',
    '556f6ffd005ed0cc823976d29606fd0be288c545377d9dd9fa2e6f9a267ea534',
  },
  'node_modules/@ondra/cordis-plugin-ondra-drive-gap/lib/store.js': {
    '99dfdb6bea1e73a8026a0b4ddad38dff69c94e99ed687fcb4230112c927eead1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/index.js': {
    'fd8826139da4353a64e0d0f7e8560d0b5b410836adb7995a23a58aee4360d5c8',
  },
  'node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/service.js': {
    '9540e3f5ee9fd121a9ffdd0fb1d93211efbc636f8deb1161ab5ad2afaeaa5d5b',
    '103af3943f35d0b78878fad25c592276d6064035331e8de1d19253409965fd80',
    '2480808090a4322e4627654450e4094966d730dae7101a9fc2da66b53582468e',
    '43625231e8e4d73ee683e63f038854056088f886d6739ee6ff0d11efeb16ad15',
    '664cb4ae454043293138d7139086294520278e975d087e1789c5fb74f75b957d',
    '0b2aacdf1f54348e849bd79be3df6b096c314219622221ab3d003169d6568443',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/stability.js': {
    '1ce926e450da26ca02e266715d64c9e8cb8bbb719fa87bd58bb3d4845ef329e9',
    '77ede26fbd94be94f1bb09db43a0746b72996bcc8710fd53564e0d3bd3c3f6c4',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/log.js': {
    '1bc2761e5dc711cd27618777c4e064dbbdc1e254742300f40aad5cd390f5c4b9',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/service.js': {
    '08656ce3a8bdc9daa5ed3ae07978454ff5e451dd506cd9e7434a83e90300ef01',
    '8a8f9ee0abb3416d71856016e95350fbf1d2dbb645f9d46e92d078f9c2f0f25d',
    'bb3fb42b3c3d78f0a2b0dad159c08c9f42f64a8e9dcb287d34a10b778acfa2e5',
    '5b4716eb9dbd114db3efdf3360fb98774b877d8d16f95aa7eafac608fa3a5f0e',
    'f97bdbeb6ddd5a3e2c8f60cee948679958275352f668161010f2bef674ff4c7c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/settings.js': {
    '5fb99e9dc68cbea359803aaa024f110910291d7039e2802f355ebc79f5593af0',
    '85f5b8b17702dcb7c9b24527852bbe073c531b5d3cca66a8e77b9de79d030763',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/service.js': {
    '4d5ab99b99a13173b2578ce2afed7cdf93fb23b8968ca86297525afa9bf05e18',
    'eae51c5edb9939c2329ac91cafd8e54588e9a28d87e445b7b85e3c48cbac4bc7',
    '82dda864236d949554038322dd1b81b98425c8fd20f955f109bb8d2ec1d0c5f5',
    '695b00781dd12de67925e4c2ba64be17056cdb736858e0f0904e5f6d95632dc2',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-humanlike/lib/service.js': {
    'd09face48cde2e5d74fa4e29660907806aaf22c6af48579f7d76d00103f6abb8',
    '1ac762c481e5e2b26fa98f627d8eb07da4108e840756fc5aacd3f30be311fb94',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-intake/lib/gap.js': {
    '9a30633250d0e8ed75912c7d880b985c8bdca92e4f21e7c27c7f91f2b97d3831',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-intake/lib/promise.js': {
    'e990c5dbe5161019bf499b645509dc0324022c7d69be2d1ee343d79fd119cd81',
    '1415c112f5cdac0555acfe5a6f89601233f3016b6c8f0de0339c8c107ce90628',
    '87c412b68a9906615a2c00e5a13e67de2b723c31e54b2c27abe3324ad1941fcd',
    '0782906a535cedcb63beeac6b903ac42bf835f5c9aea5b0902d1237f0bc10081',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/pools.js': {
    '4b481cb3e74777d399d5aac164373f5b2917c9d668109cecee50bfc074b5e748',
    '1276650ed02e7da4e3f006b6ba44d309dfb89a50a9437056bcba1569efaf4904',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/service.js': {
    'e48593e867a52c18f5406a7cc174734b851f0ba40e966cd5b298110687a6d1a0',
    '2b2227a1a52334b368f0412573883652866d667e92523d884b46fa44924febae',
    'ccdb506d16cb5e41246dd54b76219253b5bcb833e2d4498ed81878c7bb7eb964',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/store.js': {
    'a8e584177f03ad70dc69b3c8f8a4d5ee000a43a46b3c5ff575f2a7cdb62d8641',
    'beda677e45ba497244a951bc38de7e5cb5f29adaeef68536e983d21088c5dc91',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/schema.js': {
    'bdfff98b42267bb8b60425e19f6438b82d3c4942de3e03d0bbb9476a1186321d',
    'ab88b268e1c9bbc34bd92e639e795d1d51928571c6b5b94a8737aa49396ff115',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/store.js': {
    '6269a511cb0d7bab7fa88274d414b924ac20d03f0f9bc19a49be2a59773c54cf',
    'af6d4d0a526ac728037832b2856c0918c7d5df428a065a7faa73f306ef35d621',
    '9e469b86731d7c271535ad670d1ba375496fe0c37b80b47f862a33dc8e0287a9',
    '541d96f77a8d61b4b3a582c094a74fd56e393912ed31e4165674974bef102fbd',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/inject.js': {
    '0fb1b9f2dc0ffbbacf9bb4e6ec33b54f96e94f71c2642a2f76fbecd09a4e3ca2',
    '2ed60628e6c5e0de0dad4df3819ef51ad67f090f1c58abb050c9fd95be81c757',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/lexical.js': {
    '2f8621724308597974eeaac5503fbd5eedacb9aaeb9a70a2653a2c5beec5a218',
    '2e2a421218a97be0d7f5e2708e4f1733745b2a5376789b92ce259df437fdd9ee',
    '01eb77e17826f2ca3242e9e370f6cb27beef60271cadf4b521475e748d9cf3f7',
    'c3d1149aa915b5581c25c1bbd7fd8a54364e2d29f048976226ac82b0e661abd4',
    'ee7b5c625d8697a9ef07bd772569df6df36b8134b2eeaf47108d35451b0fb284',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js': {
    '1e1967fd33da7d13b0917df3342266732e18605d5412bf57e1a193cdb2a46add',
    '383545daa2f655f978daf41a89df0dcee5ff6f11cc07d40f49fa8b965e404e9d',
    'f0ce497251cb2ada9c7b332e807b3cef67a7e3ee114a4aea0e8d3c159a043e43',
    'f19e8ce951852e27f62ba89e341fa69367c008f3809237df2fb6c0f74cef4974',
    'bdbe517c40d1e9a3dee087042a61095a5bb1a78b668ee79720fd62fa0a54db27',
    '4c9bc2c9501068dc044a9c730042d39eb55cdb17d825fa87a8256ab6b4764852',
    'a63b654556b7ece8ba1f715d1a985d64672178ff08a189d45408786d53333d2f',
    'cf39e11edee0003508773dc51b740611b016ff776bfea084e1f602cb94c58b28',
    '2b05db57ac980a782b0f94bf4dba46cc69572e037cdae92c1e9af1d89828543f',
    '983c3be929a1651696a46bb50383a09f04d174b2a728aacc4286106075f1b3b1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recognition/lib/service.js': {
    'f5d40770c9e2ac5c6afab963eb74ebf29ae059844d9554f78b1b445dd6f8e9eb',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-vector/lib/service.js': {
    'c4d99aa8965b16e75a5c675477d2ebf651fcfdb2681cbc61e0243abed50a180c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/blocks.js': {
    '81684f2eead13e0ff3788260255a6a449ea7b4827bd5b49c0ee244aad25bf2df',
    'c9bbcef290dcafd2f9e98aad734f71c42a5b40bf04906d1b142319c674420c32',
    'f5e979c332c9672af89c8deb77a8ecafdc844210ac691aa6d8479e1468b8627a',
    '22763d538e421d5b5b45d9fb9acfadfbab29990ad51af85fa6de89815cb43bb8',
    '7bc097d671f34d9eb8501984289edb9f51f4501b63e0393e06a7777859c837fe',
    'd6940939a8e18d542f66138e62051db9434c58fbbf86cb82cc434be0f61be981',
    '6df2909ee5902c45aa6550c136408cc973c029eed6b70281aea2a17ee60df37e',
    '74b8328d7340192fc9c152c50ebf67e1abeb5de37186ea69ee5942cbabf56682',
    '2da2b87089186fc80cdca0007648204432368c10f4a6434e9014260669304b59',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/format.js': {
    '196e9670d78bfc75e6f0f35d748c5484015a2e1d2016355730971c72704ed199',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js': {
    '03131dee8cb79c06828d878fb9f00acfd84df3c2a2d4174e9671073443399c01',
    'e807b4bb76412b3c0ea5ed199b8e6c413dff8e91bd5180c1404d5e9642c5f020',
    'd583a9abfba50eceae3eb1b19288b132f6f3cc3f885818db87f29d4d4359bdfb',
    '3195883ed2830cbe6697a1dc857a6ab09e3edc19b3e23669983a3d64f44cad3b',
    '60959df02ed915268ca84f38c359ce23187153c74abcc1299718559ccca43c74',
  },
  'node_modules/@ondra/cordis-plugin-ondra-dream-scheduler/lib/index.js': {
    'a590014a8281b375bcb35cd9ab5ce465f48ce1908bdf5fb741b031f16f75c836',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-audit/lib/explain.js': {
    'ba30b89a77760baf9a22e405571223c144d4854d2eaef55d82d2a8ae7661f361',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-audit/lib/service.js': {
    '949e1e42f07c84c7df49126f02a90d90b2dbd3993b48314bc4d523d06a184cde',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-audit/lib/types.js': {
    'd39f2cfe5bc1793e7253bba2d241975ac7ac54b5cc67ba35b755bc8cc908b7e8',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/ownership.js': {
    'b1817a0ce4461daca537494fd29eef217890535b140a92a5a10aa0fe3958d8a6',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js': {
    'a83d3f0a2af1a3084f1dbc8011792bce5b81f28f6560c3913cfb65336f7c8e26',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-decay/lib/service.js': {
    'ed406602e72569a5cf67e07a6711e0dfe890bf22bb05fe36f994483c590f2912',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/evolution.js': {
    'f2b7130d95fb9204a657b2cf737cc02e3ae28937ca772a27bab0a17af8d2bbb8',
    'e259230e3aca7df7390a7a159b892f62ecad6c9d76a02446e842afe9c6e955c7',
    '2a0aa851049bf7ff6396e6074e44afc79a38796158912e371a507daef87e2913',
    '034021234b64c46c512eecd0ffab91871e5868ba3ea5f1e20b4b64738202bb4b',
    'cdd36df5b591bfc6cd47e4dd8ae0ec45e3925ece6cd1bf1078625d95a85204cd',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-dream/lib/branches/lightweight.js': {
    '68c4826cf989e1e90f28bca375c430777d9e9747625c0074f48cd05f2061a22e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-dream/lib/branches/surreal.js': {
    '17c769a7203a906b2270b430f26a08b2e39a66aa196d10ad2a6dff80506fef06',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/settings.js': {
    'c1fd99ad913f33c7a78dd7e8299a87ba172ea315c2e7fb7a4ac088009d34a013',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/score.js': {
    '35e74e9224f174761216ba4e4dcfc8047553d6afc392fa561a409dd7280e60fb',
  },
  'node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/ledger.js': {
    '6182dd923277b720095580936d40192161a474c8d48b98f8351d25b760fe425f',
    '63db8bbb398ee748669fd2267a4823f32ccef25831757d118ca871a83af69de7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/index.js': {
    'f831e2f317fdeb01918ea3c4a092e1285ac4ee5ada25f4268ef466d64705ae76',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/types.js': {
    '5600909ca3c860ea75bd257075849ec2fa0bcc2abd1a98e3060722c78383d64f',
    '1765699a00e66c1cf824397fe975adaea06d2185bfd0aa1833fd3cf78310f6f2',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/weights.js': {
    'b8518c2294287fc2f969095260ba03f20f1a54baf425d7c8941c81185a53c044',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/fuse.js': {
    '0c47b9ea13c9e94e1aea5d7a8211a64bc48532daebf5275afc0a2f1e58c5def9',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/types.js': {
    '6bff82aeaf7a7b25433e1faec48cc7349c04cfe8bbaa7363f3d8a2f62f6fb2ec',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/progress.d.ts': {
    '3984f17c02b592e8de4540841f2e6a659282fefbf09549694f2cad6b3de64b62',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/service.d.ts': {
    '5c080752fbf70466cf113e5c22e6c6dc67ffee44fcb435cefe48c1194f0b60da',
    'e5bd0e53ba435a90a244533618832c683484cbc4c4b907cffc03a98ff7141e23',
    'a2a8d9dab99db4d4ae8055d62da0ca48e2e13b334d754863364a3531d7a410e4',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/settings.d.ts': {
    'e603d7dcb40c125f65316b4b78bd4eca513f811bea449ddbf9ccf937fe3bb2d6',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/storage.d.ts': {
    '6dff29f4a857cb706f9d024412b69bc68d9097ea7f0cf9dd4319c16dc715faf6',
  },
  'node_modules/@ondra/cordis-plugin-ondra-relationship/lib/types.d.ts': {
    '5c0f8a1ff421beb7fc91e277ee90965fa49ce86c764787198142255ee3341b5a',
    'ff4c1afae58640f3582ce383018b95d27f2a2a12434e08d18abab3e4e2f2f1df',
    'e55f422394e5d679943fb17021d990e34cb7d85fdbca8418316e9477c6aad573',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/sensitive.js': {
    '0793def456ba32ed4420a46490814dacd50280cc6e379adc8686fc9ea7ecd72c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/extract.js': {
    '1cc8bfc17998dc021e88f8840e6c4b6d2111b3e412c044a09b3c339833e25a48',
    'f18ab11220dd408540b1c62db74a748c342cf7d57c4aa61c97f64dc07b80672f',
    '51546531a980f1d5dacbe022f9917e255fcbfa145422f5cdbcaaa52cb9e2daf8',
    '662b2e2ffe43d1b1a51b885ebc7387a171ddf133b3add17a8030dba1cf55c29d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/types.js': {
    '4c36bd7a0661c633e9a4c8cbc199bd77efdb8a91446c3580d3bf837b57096825',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/urgency.js': {
    'b96d98bfc5886bd8150da2baccbd98230f20457fa38f363693aada8ee07ac1a1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/package.json': {
    '0df9aa0c37d83ab4a83af1a85bd25b9f67e869b36e2be47e7d08dca276c1c349',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/collect.js': {
    '4fe65552f56f849292d192e2f80c24ad8e121cdf9965f8b4b7e0942c2fcb2b82',
    'e65d2f20e100cad528e42cd8739ad52273b4787e0b50eed1d4ca1d8ccb03e8e0',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/index.js': {
    '5bd6bd1ec10c6b39a3fd8ebd20decc60d6a586dff96297ea7786f08c32a5ec7e',
    '71c80a368068b60a60ade8258d9ce14380f37e15e02a53e01b4d9b2a08c92171',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/settings.js': {
    'ccca1728129b439da64ad7805d124bf7afc4d28cc4f3007e70674a6ecf94de35',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/explicit-clock.js': {
    'aa5af50cb03b84c100ff3e3dfb1168567c10fe567111e09cf0be72acd53a83d4',
    '073255725a0c7a61f19baf035eff48865058101551c63c09b4a18a4cda5bc082',
    'da0b0cebd5e9b2a3adcea7901e5a9337a5950a998c3eb4f7f7dc6e6666fbaf01',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/review.js': {
    'a02d26dc333be6cbe974a3e28b49ac7d6ed830dc9b6a95ffd641ccd6a22b2f3c',
    '1a449aa44079b9b24bd92d8307d5d335717a7d681c4b7e8528ad64805ddb546e',
    'd72ddde67e30546f1aa62cbdaa48ed05a8e917b031cb8995548c46d97ac62109',
    '7f5ca4f8bb156ef16b17e978a7156d3695c3380cebbeb8308120e9599e711faf',
    'b723716d6c53af671ea9120cf45c5766b58f375e04576f01eebf7d3c6decd755',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-gate/lib/gate.js': {
    'a79fff0ca69ee43ace313a95f17435b78996b66aac512c515da6e6a0a47eb770',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-gate/lib/index.js': {
    'b2a8b49eb8a35d33fc8d6ad99be29cd622db238ee0fd9dc939f3fc81cf8edd12',
  },
  'node_modules/@ondra/cordis-plugin-ondra-magpie/lib/external.js': {
    '28ba565a1ce201a51f81680a699dd8353b704a824fd4b280cd3e5802aff50010',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/dispatch-withdrawals.js': {
    'e79496c6ab263412781f59193a639793ec69f6d466bf94daef1af99f5d496f77',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/index.js': {
    '5d126a038f5f378fe9c0063a1d871dcf1291684e106d23334e5c3dc319b8fb21',
    'ae4dd098a2a1196aebd410e273d94399c3cd220e07f4f0dbb83285b738ec10f7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/schema.js': {
    '8caa8141f7cf836a0df38673172e0635e5a45027785cea544bdcaa7edb8861d7',
    '0ab59b1eba5923a25bc52bd72146bff8ebbfa0880121730e18e757c9c945b2c7',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/history-window.js': {
    'ee1479420e6586723d447103925acc115807f327c29389f38543d138f6b938b2',
    '4e3034b5f4f066d6e68e60e79007d08aa8f37abcf81f29f71f4943d1dccdf178',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/history_tool.js': {
    '5b5ad7e65a25179587b44f61f1df1afe0512e9c4e6219e296020cf12af9e84d7',
    '54c4ea2680e17df3abcc7894003f327f4af51260ebaa50465f5e98f582065bd1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js': {
    'b30302426df7002d64b171a01c9685b4ff897d3e99ea9e1b5cb28602d215a78e',
    '931d7183fd5722ef12767aa805e33fcb681db601797fd64bdde559f4b30c11ea',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/pack.js': {
    '2b09632b32729aa8f1230f1ecd27483f36d2ee57585ae8d361388f7096fb1299',
    '4108f96cc3766663d717a3e8546ac0b495f2baef8948235bc1bf9fcf6f2a8011',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/events.js': {
    'af6744c0c092f71fef710360c12df3d8c2aaed13b4ce8688a1fd0d7a71a00f22',
    '61a00dcd16879e1f13a8bcc0a76a9626b21af0d01b8ea61b00944626b784f49d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/event-query.js': {
    '9698e950c55e6824c0ca29286f9205a7daadcb98566899424182b1ab5bbd11e7',
    'a7bee20167a81e79c90f2f82395cef7b0e992ee8601b7d9c55a1a1a21d442f5a',
    '9f72eda3c68046a000a51c6258d5207e3dea7cb6bee65b2edf8fc9291ca0d7ba',
    'ac2a9e2ef9a3608337f4f908432457bf5421d78cd5c5e255cf0cef7fd01c07c1',
  },
  'node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/recall-stream.js': {
    '65f2a87b53dd4af846655f3d36814ea89bfaab64051595c1af8fdc9a71fbfc82',
    '598417a51dd5328f55495092df1628c8320084cfa16cf001c794f0551b8f54cb',
  },
  'node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/recall-turn.js': {
    'c0de14ae09fd64593e0e989db698b7926a0d2ee9c915eb414650c82e85fc12b8',
  },
  // Desktop plugin sources before isolated role runtimes (37647d2).
  'node_modules/@ondra/cordis-plugin-ondra-emotion-core/lib/index.js': {
    '31a4335d7124513d69f2446a429ad9cfc30862f86a879391915e919931cbce6f',
  },
  'node_modules/@ondra/cordis-plugin-ondra-emotion-diffuse/lib/index.js': {
    '86d4190a6d2394b61e2bb373f390ad491ed6da8833431158eaa294da2084196c',
  },
  'node_modules/@ondra/cordis-plugin-ondra-path-layout/lib/index.js': {
    '64659ec3917b4229cdc13fce08fecae1c6ae45c4b8360255c43566ac1915aa9a',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-loader/lib/index.js': {
    '51c08dc5df0845c10702576ced9529fd045c4b6634044e4447053c98b09a2b44',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-loader/lib/scan.js': {
    'f22526ba5f9cd50d7a3dac177d80bf01341d31f0723a3850f16cc2dd46722f8f',
  },
  'node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/index.js': {
    'e37ebb1abbf3a0328b7499cc5f02a91fe6ef9bfb28283a099b022241ecc30cbf',
  },
  'node_modules/@ondra/cordis-plugin-ondra-daily-life/lib/daily-life.js': {
    '73d2a626fb5e3ff556fb9f5db816c625896e6196f09e8b775fea6a49100e8740',
    '2ddc2be9480a8c0949f49ca8dcb69530e74ee680079481019047224328558a3c',
    '0e41dc3d8eb92eca1eefb692296373ca012450c66d5c399fd5f20b9e9d8b705f',
    '6e71b31b3abed616b814d5e51427fb0ed4a0eb341b09404224d5551b1b7d9f10',
    '06b90185b6672c38eb783c7f8e337c867d7f27cccc17fb2bed85363ba060272c',
    'e30bae31819f14e6537bd9361d6061f85fd133e81f2a2ba51792886983b85d93',
  },
  'node_modules/@ondra/cordis-plugin-ondra-daily-life/lib/daily-life-plugin.js': {
    'ce8428c9eb12869eaf52504d85bae0b4b704cbfbb99deda86433dbdf0ee8ebf1',
    'dec6a9107e0d8ce5b47f8950a3121e4a8f09731878e629e3f8df735d8932c026',
    '10ca6fd25c93fea4c32ae61289e59e28de319bbc9e31c81b68de1ec084a8e2ef',
    '8fcf9db6bd419675246ef3463b3143c959c5a14db28fb0a26eb3dc34dbb3084f',
    '5f128c48fef64faf763deff3f6ae46e40ee7b62519e8c3edb3fd59609b10ee81',
    '2d4a5255b6f284e0a9351445ea7a6b249f3bab23c6f2caeeb046cbdf7e239022',
  },
  'node_modules/@ondra/cordis-plugin-ondra-life-rhythm/lib/index.js': {
    '77127a05ab9a450941a2fb350ab4744b43c6046b7b9db303ff0e7cfce136a430',
    '3af41ee5c937d83c81ebcfa7735cb52417997fc73541558b3ff038dba244b3bf',
    'f3327af4bbcf880fb8425f2bcd91e644b0c8b44512e66501c1f6e0fc73f7dc89',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/service.js': {
    '6820f10fae3b2f919a343c42ad2838ed65c83c1d89b6cb8fdc5c3be0f9918208',
    '46d073b8bf7c4469aba348670a1a60cb503e86f5cd3ad0764095dfb558e0fc79',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/settings.js': {
    'ffa023aa34732c15b72915c0daf169ef7aef4fa4cf4a9e43d0049ea3a29e4271',
    'c58df025e73fce1e09aa266e44496d4faf93d94d5c616dc73de4738cbbabb8ac',
  },
  'node_modules/@ondra/cordis-plugin-ondra-life-rhythm/lib/activities.js': {
    'e0aa56439379dcac238a90e5682cd0d2316f49fb076c28766faa9d15d9af252c',
    'cd963f4478e5d17151f836e06d1495de89bc5c8b0f0bc382f8716988b3c30a3b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-life-rhythm/lib/service.js': {
    'dfdcb34a38e9e16cc2f83e99fa994e514680ec6eeb8134376335a51afa85402a',
    '3d9773f3ae83300521a432c74b44f373d80df9ef90b9bd691519888442a4b7dc',
  },
  'node_modules/@ondra/cordis-plugin-ondra-daily-life/lib/daily-planning.js': {
    'b8324c35906e2951398d7769a773c40138588f01f39e2e3dfe6552fdefc73f15',
    '013226e5ccfc50de4b3fae8d30d13cee46f2b4f3cf5cad2a58d0a2d7d41bd8ea',
  },
  'node_modules/@ondra/cordis-plugin-ondra-daily-life/package.json': {
    '0b82cbe578f8e6cff791cd8adf683c11a9be434703ebbd8fb0f8cb895d4aa6eb',
    '98fef10711ac7ec8209157c2117ae35a78164ad9b39a84b9c394a3f23f8c55c4',
  },
  'node_modules/@ondra/cordis-plugin-ondra-life-rhythm/package.json': {
    '73c99764bba8f8ff00e4bf9f252021adaf915aaf036cde6f6119b29108208da5',
    '2705d0cacfc9f7828d61d3115962a7b5155465f30a0ada10510e8e772c5fc7e5',
  },
  'node_modules/@ondra/cordis-plugin-ondra-proactive-reason/package.json': {
    'fac57c3940a9c6cec8d217b53f5d9fa589d17462aaa1156d04d56c11c0478c81',
    'b11f3e0a0ef4a1674007ca69d2b82d3580e49b44493c80fe04b6a0313498e79b',
  },
  'node_modules/@ondra/cordis-plugin-ondra-persona-core/package.json': {
    '60e2712d337274555352ed7d7b12b25d4146ddf3b120d789ee75144fb1eeec85',
    '6c8642b70ed3f1469abe5b6af0a1d7e09388d5b5b8cac644e547e9d3f2a08e8d',
  },
  'node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/chat-time.js': {
    '9557a23529c9363a9d4e3d51a80fe04a3e40dd5f4a953b39e1604824d17f1f8a',
    '0c7df95b8ec02c7fe694131d4580d12e227be0828930d8e9f3d44d0af77da77e',
  },
  'node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/settings.js': {
    'bae1fa27f58955f305a1db06cd30c4c514ad6edc214be2a72e81288db240f142',
  },
};
