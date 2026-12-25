window.BENCHMARK_DATA = {
  "lastUpdate": 1798201016034,
  "repoUrl": "https://github.com/Verilean/lean-tea",
  "entries": {
    "HTTP throughput (lean-tea reactor vs nginx)": [
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "343a3121239c62969b918942a959e60a8eb75ffa",
          "message": "Merge pull request #7 from Verilean/docs/typed-rpc-workflow\n\ndocs: typed RPC workflow in docs/ (delete TUTORIAL.md); bench → gh-pages",
          "timestamp": "2026-07-02T13:05:56+09:00",
          "tree_id": "04ed16c076a87bb706879ef6ccd7e148d91f02d8",
          "url": "https://github.com/Verilean/lean-tea/commit/343a3121239c62969b918942a959e60a8eb75ffa"
        },
        "date": 1782965843122,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea reactor /health",
            "value": 51935,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 54687,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 39168,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 105673,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 99809,
            "unit": "RPS"
          },
          {
            "name": "lean-tea/nginx /health %",
            "value": 49,
            "unit": "%"
          },
          {
            "name": "lean-tea/nginx /json %",
            "value": 55,
            "unit": "%"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "f8742e446de463bfc51e6877746e2edb3b9734d6",
          "message": "Merge pull request #8 from Verilean/docs/typed-rpc-workflow\n\nbench: custom chart grouped by endpoint (lean-tea vs nginx on one graph)",
          "timestamp": "2026-07-02T13:30:57+09:00",
          "tree_id": "317794970befe1368515b32a28cc7e773063b801",
          "url": "https://github.com/Verilean/lean-tea/commit/f8742e446de463bfc51e6877746e2edb3b9734d6"
        },
        "date": 1782966806987,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea reactor /health",
            "value": 50886,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 56433,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 39711,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 117994,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 104402,
            "unit": "RPS"
          },
          {
            "name": "lean-tea/nginx /health %",
            "value": 43,
            "unit": "%"
          },
          {
            "name": "lean-tea/nginx /json %",
            "value": 54,
            "unit": "%"
          }
        ]
      }
    ],
    "HTTP throughput (lean-tea backends vs nginx)": [
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "025b176533899e9d16bd8212da62658b8564b0c9",
          "message": "Merge pull request #9 from Verilean/docs/typed-rpc-workflow\n\nDocs/typed rpc workflow",
          "timestamp": "2026-07-02T14:25:37+09:00",
          "tree_id": "6987ad3d2ff4c7510714ec385fc9d549e53a3f5a",
          "url": "https://github.com/Verilean/lean-tea/commit/025b176533899e9d16bd8212da62658b8564b0c9"
        },
        "date": 1782970124475,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2939,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2925,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2822,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 85392,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 88099,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70693,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 105966,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 107321,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83809,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 113132,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 104302,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "ee8661150c8a81ca9cdb6c4f11060af1ce5c2859",
          "message": "Merge pull request #10 from Verilean/fix/bench-chart-suite\n\nfix(bench): chart was showing a stale suite — multi-loop reactor was hidden",
          "timestamp": "2026-07-02T15:04:27+09:00",
          "tree_id": "15151d3d6359dc471d56c4f6576f5950d8cbc972",
          "url": "https://github.com/Verilean/lean-tea/commit/ee8661150c8a81ca9cdb6c4f11060af1ce5c2859"
        },
        "date": 1782972463560,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2820,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2707,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2809,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88948,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 90237,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72227,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 107828,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 107731,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 85368,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 121377,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 105848,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7051e7ac4bf9f1dc073086e3f4f5f1513e154717",
          "message": "Merge pull request #11 from Verilean/feat/leanjs-do-for-loops\n\nLeanJs: do-blocks with for / while / let mut / reassignment",
          "timestamp": "2026-07-03T12:23:41+09:00",
          "tree_id": "684cb2bcfc53d9c846ca472c96f9aeb31c66f13c",
          "url": "https://github.com/Verilean/lean-tea/commit/7051e7ac4bf9f1dc073086e3f4f5f1513e154717"
        },
        "date": 1783049210093,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2671,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2866,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2763,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 92984,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 94507,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75923,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 112351,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 112913,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 89288,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 110314,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 114949,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "41f5353816663b416fc579c850c0d0354f57e6d5",
          "message": "Merge pull request #12 from Verilean/chore/rename-lean-tea-and-apache-license\n\nAdd Apache-2.0 LICENSE + rename lean-elm → lean-tea (Reservoir)",
          "timestamp": "2026-07-16T05:02:44+09:00",
          "tree_id": "9a38177424083568026f7dfe3274c1967c989baf",
          "url": "https://github.com/Verilean/lean-tea/commit/41f5353816663b416fc579c850c0d0354f57e6d5"
        },
        "date": 1784145950950,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2891,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2673,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2865,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 94660,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 96269,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75041,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 112842,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 113615,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 89745,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 118908,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 113549,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "295ca1a3271032043cef702c1c4643f06e82e967",
          "message": "Merge pull request #13 from Verilean/feat/openssl-https-client\n\nAdd an OpenSSL HTTPS client (LeanTea.Net.TlsClient)",
          "timestamp": "2026-07-18T11:46:15+09:00",
          "tree_id": "5fe5ca4c1291aabfdc4c31cea117f749ca50b675",
          "url": "https://github.com/Verilean/lean-tea/commit/295ca1a3271032043cef702c1c4643f06e82e967"
        },
        "date": 1784342959238,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2783,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2915,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2827,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 95527,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 95759,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 77159,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 113430,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 114419,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 90386,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 117156,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 113643,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "db018dd94b476eb8f7f6789fcaa564f743aa271d",
          "message": "Merge pull request #14 from Verilean/feat/openssl-https-client\n\nRoute serving exes' outbound HTTPS through the native TLS client",
          "timestamp": "2026-07-18T15:18:22+09:00",
          "tree_id": "8817b9647bf234645b56edc72fb9c6bda76a5a26",
          "url": "https://github.com/Verilean/lean-tea/commit/db018dd94b476eb8f7f6789fcaa564f743aa271d"
        },
        "date": 1784355705506,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3966,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3796,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3793,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 139916,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 148049,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 112593,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 171958,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 172319,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 129635,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 220925,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 214187,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "d63e761bb8b11b1ffa22915d697f9829175cb6ff",
          "message": "Merge pull request #15 from Verilean/fix/agent-dashboard-parens\n\nFix missing parens breaking agent_dashboard_serve build",
          "timestamp": "2026-07-18T15:18:39+09:00",
          "tree_id": "6da0824c72269b8994f14a62cb33fcf7212b798c",
          "url": "https://github.com/Verilean/lean-tea/commit/d63e761bb8b11b1ffa22915d697f9829175cb6ff"
        },
        "date": 1784355893470,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2855,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2689,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2809,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89718,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 90355,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72915,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 107818,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 107377,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 84863,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 109616,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 99513,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "01509ec1797557372bac66443246b6692342a88d",
          "message": "Merge pull request #16 from Verilean/tui-timer-ticks\n\nTui.App: timer ticks for live monitors + tolerate missing TTY",
          "timestamp": "2026-07-18T15:27:08+09:00",
          "tree_id": "39537480243bad22159bd3891d69958d1c6c79be",
          "url": "https://github.com/Verilean/lean-tea/commit/01509ec1797557372bac66443246b6692342a88d"
        },
        "date": 1784356224761,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2624,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2576,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2592,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88918,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 81247,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 52897,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 112116,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 113868,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 89656,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 113655,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 114879,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "3c96270b131f6cab3b7fa41e8b0cfe73655b5481",
          "message": "Merge pull request #17 from Verilean/feat/zellij-mcp\n\nAdd zellij_mcp_serve — MCP server driving Zellij panes",
          "timestamp": "2026-07-18T15:43:00+09:00",
          "tree_id": "803099c8e16d57c1d1ed51a59344a8957c290133",
          "url": "https://github.com/Verilean/lean-tea/commit/3c96270b131f6cab3b7fa41e8b0cfe73655b5481"
        },
        "date": 1784357170659,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2806,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2945,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2772,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 95406,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 96200,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 76425,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 113972,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 114429,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 90003,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 127171,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 111346,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "4e196b88d7f1db79ed3135c2cda80a4c46e29a06",
          "message": "Merge pull request #18 from srghma/patch-1\n\njs does not have `let mut` keyword -> remove",
          "timestamp": "2026-09-04T08:05:26+09:00",
          "tree_id": "99fc887ca56e1cd20de3dfc3d79f698fc19a235f",
          "url": "https://github.com/Verilean/lean-tea/commit/4e196b88d7f1db79ed3135c2cda80a4c46e29a06"
        },
        "date": 1788476929285,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2917,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2776,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2834,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88390,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 90020,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72661,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 105781,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 107337,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83878,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 113060,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 101960,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "8f51f1d3ba4bdec7bfb3e10c5a007422e52226d7",
          "message": "Merge pull request #19 from srghma/patch-2\n\nuse multiline strings",
          "timestamp": "2026-09-04T08:06:05+09:00",
          "tree_id": "d012de852845e23405b3c53e8695881b20d7f4d9",
          "url": "https://github.com/Verilean/lean-tea/commit/8f51f1d3ba4bdec7bfb3e10c5a007422e52226d7"
        },
        "date": 1788477125096,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2959,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2953,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2883,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88847,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 88289,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 69268,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 103468,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 104831,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83111,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 111745,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 101533,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a79bfe3aae969e6b49d7a3bff39f2024161d2574",
          "message": "Merge pull request #20 from Verilean/feat/vision-qa\n\nLLM-based vision QA with a local VLM (+ model-selection bench)",
          "timestamp": "2026-10-08T00:19:50+09:00",
          "tree_id": "98af2af1a9602dbf2932e8a2404e12babef3f561",
          "url": "https://github.com/Verilean/lean-tea/commit/a79bfe3aae969e6b49d7a3bff39f2024161d2574"
        },
        "date": 1791386571294,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 4143,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 4229,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 4316,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 190335,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 201286,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 157793,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 228191,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 230805,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 181653,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 244438,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 261194,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "62004db9ede0cd072a09909c8dd252fccc751f6f",
          "message": "Merge pull request #21 from Verilean/feat/static-site\n\nLeanTea.Site: generic static site generator (gen_site generalised)",
          "timestamp": "2026-10-10T15:47:43+09:00",
          "tree_id": "6a2c7c70112238a2048b5dae028108e32e1b0f4c",
          "url": "https://github.com/Verilean/lean-tea/commit/62004db9ede0cd072a09909c8dd252fccc751f6f"
        },
        "date": 1791615059655,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2706,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2649,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2741,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 86126,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 86376,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 68963,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 105655,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 105399,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83333,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 102534,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 104874,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "4709029de21bfa6ec6e7ce5183d3aa95a03e6466",
          "message": "Merge pull request #23 from Verilean/fix/tui-raw-row-column\n\nFix TUI rows drifting right in raw mode (#22)",
          "timestamp": "2026-10-10T16:28:09+09:00",
          "tree_id": "7be7ebce4b2931ddf3606f432203193adee32ded",
          "url": "https://github.com/Verilean/lean-tea/commit/4709029de21bfa6ec6e7ce5183d3aa95a03e6466"
        },
        "date": 1791617480706,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2967,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3038,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2881,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88982,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 90302,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72320,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 105348,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 106636,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 84407,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 113865,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 102349,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "ba7df91fb86d090d84e877f451070a4e4185706c",
          "message": "Merge pull request #24 from Verilean/feat/tui-mouse-resize\n\nTUI: mouse, resize tracking, wide characters, incremental repaint",
          "timestamp": "2026-10-11T17:19:04+09:00",
          "tree_id": "4a79b84e24b44f437e2679fd9df54e3a30896367",
          "url": "https://github.com/Verilean/lean-tea/commit/ba7df91fb86d090d84e877f451070a4e4185706c"
        },
        "date": 1791706935967,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2975,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3039,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3002,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89845,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 91101,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73060,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 104433,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 105109,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83397,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 109730,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 102968,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "6e1bd6eb7a60530d52c2c3f2726f656326adc444",
          "message": "Merge pull request #25 from Verilean/feat/breezehollow\n\nBreezehollow three.js demo + LeanJs ergonomics (errors, checks, record update)",
          "timestamp": "2026-10-12T09:42:51+09:00",
          "tree_id": "7e0d199486cca9cc965b2ae9f5b5d6e0c6f0caea",
          "url": "https://github.com/Verilean/lean-tea/commit/6e1bd6eb7a60530d52c2c3f2726f656326adc444"
        },
        "date": 1791765967222,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3733,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3790,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3785,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 117585,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 120249,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 89249,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 145061,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 149571,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 111215,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 182463,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 160047,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "49582215aff4a354a4a4df202fc9755b7e95c40e",
          "message": "Merge pull request #26 from Verilean/feat/qa-studio\n\nQA Studio: write vision_qa tests by chatting with a local VLM",
          "timestamp": "2026-10-12T10:38:04+09:00",
          "tree_id": "e2fc6fb4491f54c92b68e3e8d9ce3dfb99901b5a",
          "url": "https://github.com/Verilean/lean-tea/commit/49582215aff4a354a4a4df202fc9755b7e95c40e"
        },
        "date": 1791769286496,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2848,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2832,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2887,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89444,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 88705,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70912,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 107089,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 106848,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 84499,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 101361,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 99221,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "85c6c113f3d47eff9494cc65e4a002c5e4c95068",
          "message": "Merge pull request #27 from Verilean/fix/breezehollow-concurrent\n\nbreezehollow: serve concurrently (keep-alive connection blocked other clients)",
          "timestamp": "2026-10-12T10:38:29+09:00",
          "tree_id": "8ca7d8428f85f3c2fc345279c9f2c708cbc0d50b",
          "url": "https://github.com/Verilean/lean-tea/commit/85c6c113f3d47eff9494cc65e4a002c5e4c95068"
        },
        "date": 1791769486652,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2748,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2646,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2820,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88630,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 89918,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70975,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 106423,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 106214,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83875,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 104174,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 107710,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "15d03555f6b2cff4278499feaf76666b560c3659",
          "message": "Merge pull request #28 from Verilean/feat/qa-studio-games\n\nQA Studio: browser games and sites behind a login (--profile, --clip, settle, wait_until)",
          "timestamp": "2026-10-13T00:12:59+09:00",
          "tree_id": "9d31228eebfc6129672736bef05b4bbb8bb56d12",
          "url": "https://github.com/Verilean/lean-tea/commit/15d03555f6b2cff4278499feaf76666b560c3659"
        },
        "date": 1791818177495,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2931,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2848,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2960,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89383,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 90235,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 71832,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 104284,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 105201,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 82944,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 109879,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 105114,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c7777d6f5a06cc3aed31654c63a5b843bcfb7720",
          "message": "Merge pull request #29 from Verilean/feat/qa-studio-dev-loop\n\nQA Studio: restart without losing the browser or the recording",
          "timestamp": "2026-10-13T02:43:15+09:00",
          "tree_id": "184a29f88a794e026c57a3da7a7aefcacb1a1b4b",
          "url": "https://github.com/Verilean/lean-tea/commit/c7777d6f5a06cc3aed31654c63a5b843bcfb7720"
        },
        "date": 1791827193350,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2826,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2783,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2867,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 86209,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 88970,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70858,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 104754,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 105698,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 83052,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 106829,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 98065,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "6db17b938551eec51df7fd6e60f3577e6384341e",
          "message": "Merge pull request #30 from Verilean/feat/qa-studio-plan\n\nQA Studio: plan a broad instruction, loops in scripts, edit the recording",
          "timestamp": "2026-10-24T13:57:22+09:00",
          "tree_id": "a26463cfcb7e7f823710348e0dbf5de8769c6520",
          "url": "https://github.com/Verilean/lean-tea/commit/6db17b938551eec51df7fd6e60f3577e6384341e"
        },
        "date": 1792818025502,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3751,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3511,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3662,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 121247,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 120517,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 95007,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 146461,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 147782,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 117927,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 156620,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 149968,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a775440e7da2afb3f0d822d35f6d5e6fa716f8c2",
          "message": "Merge pull request #31 from Verilean/feat/qa-studio-elements\n\nQA Studio: the model reads the screen, the user picks; scenarios, OCR, text scripts",
          "timestamp": "2026-10-24T14:25:29+09:00",
          "tree_id": "0c0dd77478d4790d2067cd4caa8ad1679c754dd4",
          "url": "https://github.com/Verilean/lean-tea/commit/a775440e7da2afb3f0d822d35f6d5e6fa716f8c2"
        },
        "date": 1792819707505,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 4991,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 4757,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 4722,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 146085,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 150583,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 121687,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 180436,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 180989,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 147312,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 193702,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 182632,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c714d667ed74aa66fb204aa63ceb52fbcab07150",
          "message": "Merge pull request #31 from Verilean/feat/qa-studio-elements\n\nQA Studio: the model reads the screen, the user picks; scenarios, OCR, text scripts",
          "timestamp": "2026-10-24T14:25:29+09:00",
          "tree_id": "0c0dd77478d4790d2067cd4caa8ad1679c754dd4",
          "url": "https://github.com/Verilean/lean-tea/commit/c714d667ed74aa66fb204aa63ceb52fbcab07150"
        },
        "date": 1792821794414,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2823,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2868,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2843,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 85327,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 88816,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70764,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 107931,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 108084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87131,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 107860,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 106239,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "534efc07441d6e9f8e2de2be467cd54994335841",
          "message": "Merge pull request #32 from Verilean/feat/breezehollow-heroine\n\nBreezehollow: a rigged anime heroine with flight",
          "timestamp": "2026-10-28T14:39:18+09:00",
          "tree_id": "a5849041b4666c8bca1e0b683d3989d174530789",
          "url": "https://github.com/Verilean/lean-tea/commit/534efc07441d6e9f8e2de2be467cd54994335841"
        },
        "date": 1793166138739,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 4874,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 5414,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 5318,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 152104,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 153045,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 122767,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 180691,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 180884,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 147694,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 189212,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 180743,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "92e9ffe120a73aa1a655c2967f08231ba26ac6ff",
          "message": "Merge pull request #34 from Verilean/feat/leanjs-typed-rules\n\nLeanJs: types checked by Lean; Breezehollow rules typed",
          "timestamp": "2026-10-28T14:39:50+09:00",
          "tree_id": "f632ac609ec36994e53c3803c5fb7e93cbbcd1b8",
          "url": "https://github.com/Verilean/lean-tea/commit/92e9ffe120a73aa1a655c2967f08231ba26ac6ff"
        },
        "date": 1793166341484,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2744,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2758,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2861,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89788,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 89535,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 71038,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 103533,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 108216,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 86866,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 108716,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 108002,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a7ee790dcfe604fee6a79ea134b1d79be2651d8f",
          "message": "Merge pull request #35 from Verilean/feat/oauth2-gate\n\nAuth: OAuth2 gate for any provider, a sign-in proxy, TLS instead of curl",
          "timestamp": "2026-10-29T23:20:00+09:00",
          "tree_id": "6b0f1355f078c65279b131d4ffb210cba40e0d01",
          "url": "https://github.com/Verilean/lean-tea/commit/a7ee790dcfe604fee6a79ea134b1d79be2651d8f"
        },
        "date": 1793283792252,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 4233,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 4270,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 4124,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 124506,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 124691,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 97937,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 148553,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 148196,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 120249,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 156516,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 153974,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c46982c1631581212f4922fd9f2950f822ffbcdd",
          "message": "Merge pull request #36 from Verilean/feat/websocket-server\n\nWebSocket server (RFC 6455)",
          "timestamp": "2026-11-24T07:23:48+09:00",
          "tree_id": "0a80f312fc1bf0253e83c1362c866481729afe35",
          "url": "https://github.com/Verilean/lean-tea/commit/c46982c1631581212f4922fd9f2950f822ffbcdd"
        },
        "date": 1795472834606,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3097,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3083,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3052,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 88885,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 92904,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73023,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 109380,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 110387,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 88368,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 136959,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 143270,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "5f46499730628c17b8ce8824cc0970507625dc64",
          "message": "Merge pull request #37 from Verilean/chore/lean-v4.36.0\n\nLean toolchain v4.36.0",
          "timestamp": "2026-11-24T07:55:34+09:00",
          "tree_id": "0c43061de2ae1b8ef0f96815b633ab2612bcd320",
          "url": "https://github.com/Verilean/lean-tea/commit/5f46499730628c17b8ce8824cc0970507625dc64"
        },
        "date": 1795474718499,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3832,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 4270,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 4373,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 144683,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 142955,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 112947,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 176165,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 178343,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 146478,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 219589,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 213665,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "51203fca9156f46daf5973f53312a6f57b98f666",
          "message": "Merge pull request #38 from Verilean/fix/ci-yaml\n\nci: quote the WebSocket step name so the workflow parses",
          "timestamp": "2026-11-24T10:11:24+09:00",
          "tree_id": "b0083b231a9355e529a7358cd42cf21486e4e9c8",
          "url": "https://github.com/Verilean/lean-tea/commit/51203fca9156f46daf5973f53312a6f57b98f666"
        },
        "date": 1795482880803,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 3416,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 3188,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3357,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 91939,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 96454,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75926,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 111374,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 112224,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 89865,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 136583,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 142635,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "48bb6376fd11f00be223e8b0ea36bd8d59bf957d",
          "message": "Merge pull request #47 from Verilean/fix/misc-hardening\n\nS3 server date check, git option injection, passkey counter/UP/UTF-8",
          "timestamp": "2026-11-24T10:14:01+09:00",
          "tree_id": "88baaff2138bf33960d16d12b163176f159994b0",
          "url": "https://github.com/Verilean/lean-tea/commit/48bb6376fd11f00be223e8b0ea36bd8d59bf957d"
        },
        "date": 1795483061264,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2105,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2063,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1994,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 124488,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 126111,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 88320,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 154598,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 160194,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 114541,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 220538,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 222705,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "65da6906310eb01fe501e9ef5f84af66a27a0700",
          "message": "Merge pull request #48 from Verilean/fix/ws-origin-csrf\n\nWebSocket origin checks and gateRouter; __Host- CSRF cookie when secure",
          "timestamp": "2026-11-24T10:21:05+09:00",
          "tree_id": "95ab4c0692baabc68713992b969847f67e137bd9",
          "url": "https://github.com/Verilean/lean-tea/commit/65da6906310eb01fe501e9ef5f84af66a27a0700"
        },
        "date": 1795483463709,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1768,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1789,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1791,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 105442,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 105453,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 74181,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 127655,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 128323,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 93359,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 180983,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 182382,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a0bef1ef07a7d23ce84f3dd13ce118f22b9d51f1",
          "message": "Merge pull request #49 from Verilean/feat/template-escape\n\nTemplate: escape {{x}} by default, {{{x}}} for HTML inserted as is",
          "timestamp": "2026-11-24T10:21:24+09:00",
          "tree_id": "66efd24ec229f1a8192c88c4c1416ff22da7d466",
          "url": "https://github.com/Verilean/lean-tea/commit/a0bef1ef07a7d23ce84f3dd13ce118f22b9d51f1"
        },
        "date": 1795483651926,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1869,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1864,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1862,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 106023,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 107340,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75786,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 125767,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 126576,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 92067,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 183488,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183144,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "e4313351406a172f96b18232065b44f5487d35d0",
          "message": "Merge pull request #50 from Verilean/fix/mcp-bind-token\n\nMcp/Server: never fall back to 0.0.0.0; an allowed Origin still needs the token",
          "timestamp": "2026-11-24T10:49:13+09:00",
          "tree_id": "5155d4ddeaa9fb6f6e416092c4ea3d7c864ffb4c",
          "url": "https://github.com/Verilean/lean-tea/commit/e4313351406a172f96b18232065b44f5487d35d0"
        },
        "date": 1795485152975,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1663,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1627,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1595,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 114714,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 118246,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75928,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 146320,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 148036,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 99484,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 245475,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 245035,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "716f172fdbc91a58e299b2661b8dd7cd204e7f39",
          "message": "Merge pull request #54 from Verilean/chore/sqlite-3.54.1\n\nUpdate the vendored SQLite amalgamation from 3.50.4 to 3.54.1",
          "timestamp": "2026-11-24T10:50:33+09:00",
          "tree_id": "69a9efdff1d49019ee52b31ab8d3b26e606065ca",
          "url": "https://github.com/Verilean/lean-tea/commit/716f172fdbc91a58e299b2661b8dd7cd204e7f39"
        },
        "date": 1795485433894,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2998,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2922,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 3020,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 170117,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 182091,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 114340,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 217905,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 221547,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 147812,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 353530,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 349553,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7af7ec15d563f153ceea8ba693195af397a306a0",
          "message": "Merge pull request #55 from Verilean/fix/markdown-pipe-paragraph\n\nMarkdown: a pipe line with no separator row is paragraph text",
          "timestamp": "2026-11-26T09:21:34+09:00",
          "tree_id": "5ae00892df046d68ef8356ef31b38f639c05f394",
          "url": "https://github.com/Verilean/lean-tea/commit/7af7ec15d563f153ceea8ba693195af397a306a0"
        },
        "date": 1795652690328,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1630,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1635,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1617,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 80193,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 77805,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 57273,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 93864,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 94705,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 69076,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 141015,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 134349,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "3a35ed2adaae8b76569bcca94c06eeaf48edc00a",
          "message": "Merge pull request #56 from Verilean/leanjs-embed\n\nLeanJs: leanjs_file% compiles a .leanjs file at build time",
          "timestamp": "2026-11-26T09:21:49+09:00",
          "tree_id": "0729160cec61c28b7de7e9e1483d79c6359edcdb",
          "url": "https://github.com/Verilean/lean-tea/commit/3a35ed2adaae8b76569bcca94c06eeaf48edc00a"
        },
        "date": 1795652871618,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1912,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1953,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1925,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 124783,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 126016,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 89230,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 152435,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 152665,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 114083,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 216381,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 217652,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "d3ebeed519035437a244ee2577670ff62ebc3a68",
          "message": "Merge pull request #57 from Verilean/feat/proxy-multiuser\n\nauth_proxy: per-user upstreams on Unix sockets, streaming and WebSockets",
          "timestamp": "2026-11-27T09:08:25+09:00",
          "tree_id": "00ebd36865226b44579cb9d558d6f1229c8f786c",
          "url": "https://github.com/Verilean/lean-tea/commit/d3ebeed519035437a244ee2577670ff62ebc3a68"
        },
        "date": 1795738304014,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2864,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2797,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2862,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 169420,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 175607,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 113597,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 216801,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 219831,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 147035,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 351550,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 349770,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "f47f9444cef572d1be377a2a568ef9fa180e0c5c",
          "message": "Merge pull request #58 from Verilean/fix/runtime-js-comment\n\nruntime.js: a JavaScript comment, not a Lean one",
          "timestamp": "2026-11-27T23:53:19+09:00",
          "tree_id": "e4bbdae2ec89f561a92499b71fde051df95410e2",
          "url": "https://github.com/Verilean/lean-tea/commit/f47f9444cef572d1be377a2a568ef9fa180e0c5c"
        },
        "date": 1795791386502,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1760,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1768,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1745,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 106594,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 107547,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 75444,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 126137,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 127190,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 92282,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 184009,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 184347,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a788d55449f84b45bc6125b2261bf171ed89a483",
          "message": "Merge pull request #59 from Verilean/feat/proxy-subpath\n\nauth_proxy: apps under path prefixes, guest routes, login lists",
          "timestamp": "2026-11-29T09:27:22+09:00",
          "tree_id": "0d525fae19f039cbf2ad0c10a4b34196b0c284b2",
          "url": "https://github.com/Verilean/lean-tea/commit/a788d55449f84b45bc6125b2261bf171ed89a483"
        },
        "date": 1795912241789,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1461,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1474,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1473,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 79228,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 80735,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 56761,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 90151,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 94980,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 68504,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 142473,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 140539,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "0d3726e00853ccfb5236b48710eeb85bf03533c2",
          "message": "Merge pull request #60 from Verilean/fix/sheet-model-encoding\n\nSheet: a model encoding that survives header trimming",
          "timestamp": "2026-11-29T11:03:30+09:00",
          "tree_id": "740818bdb6731b6dc8a10e1aa09fe45e55555257",
          "url": "https://github.com/Verilean/lean-tea/commit/0d3726e00853ccfb5236b48710eeb85bf03533c2"
        },
        "date": 1795918051853,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1647,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1612,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1608,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 115619,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 117107,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 76752,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 145892,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 148339,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 99981,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 242709,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 244425,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7fcbb7f13816d76394680202ead1bcddc56c8d71",
          "message": "Merge pull request #61 from Verilean/sqlite-close\n\nSqlite.close: no second sqlite3_close on freed memory",
          "timestamp": "2026-11-29T13:23:02+09:00",
          "tree_id": "e296f0367fd0802c6d7c2f35dc2ac5d6b837701f",
          "url": "https://github.com/Verilean/lean-tea/commit/7fcbb7f13816d76394680202ead1bcddc56c8d71"
        },
        "date": 1795926376500,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1710,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1614,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1689,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 105212,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 105976,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73626,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 125251,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 125574,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 92146,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 182936,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183614,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "b3ae39918de66de1588efb10b2730a173206bb49",
          "message": "Merge pull request #63 from Verilean/httpclient-scan\n\nHttpClient: resume the head scan, resolve names with Std.Async.DNS",
          "timestamp": "2026-11-29T13:24:09+09:00",
          "tree_id": "5b87ef20e3902ca61f05cec55f503553428188a8",
          "url": "https://github.com/Verilean/lean-tea/commit/b3ae39918de66de1588efb10b2730a173206bb49"
        },
        "date": 1795926576836,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1481,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1495,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1511,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 76445,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 79946,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 56534,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 94193,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 94508,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 68769,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 136452,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 139124,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c91d8615bfbc7f1a9af79236506b38d1d44396fe",
          "message": "Merge pull request #64 from Verilean/feat/sheet-persist\n\nSheet: keep the sheet on disk with --data DIR",
          "timestamp": "2026-12-02T08:46:08+09:00",
          "tree_id": "3bbc5b1a6657649106d0e42ffd87ed11b4930487",
          "url": "https://github.com/Verilean/lean-tea/commit/c91d8615bfbc7f1a9af79236506b38d1d44396fe"
        },
        "date": 1796168989500,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2097,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2132,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2128,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 133563,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 131914,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 92962,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 157417,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 162317,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 119405,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 221545,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 213662,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "8bec6e6517af2206b27caba101b5a05632b8fc5c",
          "message": "Merge pull request #65 from Verilean/os-private-file\n\nOs.PrivateFile: create files with mode 0600 given to open(2)",
          "timestamp": "2026-12-04T17:41:11+09:00",
          "tree_id": "b7f13ae31767cd59f2affa10148a3d0dad1ae67b",
          "url": "https://github.com/Verilean/lean-tea/commit/8bec6e6517af2206b27caba101b5a05632b8fc5c"
        },
        "date": 1796373875437,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1532,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1535,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1527,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 80206,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 80482,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 56758,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 91506,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 95943,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 69394,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 141648,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 141524,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "b199dd2881c0e134c042b05d021ed67f6afccd98",
          "message": "Merge pull request #66 from Verilean/metrics-prometheus\n\nMetrics.Prometheus: the text exposition format",
          "timestamp": "2026-12-04T17:41:30+09:00",
          "tree_id": "8fe4f4a07f3154ff08d3cf87a82a28718aca2013",
          "url": "https://github.com/Verilean/lean-tea/commit/b199dd2881c0e134c042b05d021ed67f6afccd98"
        },
        "date": 1796374075226,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1454,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1385,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1418,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 78668,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 78705,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 56764,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 95511,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 96421,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 69551,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 133428,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 140459,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "fb0216d4f7880ce138362260f145b85da6943ee2",
          "message": "Merge pull request #67 from Verilean/wake\n\nWake: a counter its waiters sleep on",
          "timestamp": "2026-12-04T18:00:11+09:00",
          "tree_id": "c285576fe58b9e93de54a08a234873a9854d44cc",
          "url": "https://github.com/Verilean/lean-tea/commit/fb0216d4f7880ce138362260f145b85da6943ee2"
        },
        "date": 1796375012032,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1471,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1422,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1416,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 80305,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 78892,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 57551,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 96575,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 96831,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 70123,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 141664,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 142488,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c141a66d94d73154988838524529399ab2d5056e",
          "message": "Merge pull request #68 from Verilean/mcp-args\n\nMcp: tool-argument getters, jsonContent and schema shorthands",
          "timestamp": "2026-12-06T23:04:15+09:00",
          "tree_id": "115d910529a2da2b4bf5eef79c28579f0dfc3c09",
          "url": "https://github.com/Verilean/lean-tea/commit/c141a66d94d73154988838524529399ab2d5056e"
        },
        "date": 1796566056251,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1535,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1472,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1487,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 80377,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 81306,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 57432,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 95499,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 92366,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 68322,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 140351,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 141351,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "fe0357337767c7cc61f5b77f8d6d9fa3db6353f9",
          "message": "Merge pull request #69 from Verilean/mcp-stdio-bridge\n\nMcp: stdioBridge, a stdio client for an HTTP MCP server",
          "timestamp": "2026-12-06T23:04:31+09:00",
          "tree_id": "f16dbb654371c56a3d3eee20cff66ab8a662f4b9",
          "url": "https://github.com/Verilean/lean-tea/commit/fe0357337767c7cc61f5b77f8d6d9fa3db6353f9"
        },
        "date": 1796566238347,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1772,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1830,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1796,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 114558,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 114260,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 81362,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 143414,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 147463,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 104997,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 188295,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 187845,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "3e423fd02e7bcb78bcba6e1f77efa64fd323561f",
          "message": "Merge pull request #70 from Verilean/feat/site-sitemap\n\nSite: sitemap, robots.txt and canonical links for the docs site",
          "timestamp": "2026-12-09T22:16:12+09:00",
          "tree_id": "3118f477e23ccd0e251de6b9c2842b6bb6d37dc3",
          "url": "https://github.com/Verilean/lean-tea/commit/3e423fd02e7bcb78bcba6e1f77efa64fd323561f"
        },
        "date": 1796822360849,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1827,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1799,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1802,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 106947,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 108337,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 76558,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 125420,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 127246,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 92142,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 182566,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 184269,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "bc0be986df2553139e9a2c6436faeb762b9ba2f2",
          "message": "Merge pull request #71 from Verilean/feat/sheet-spreadsheet\n\nSheet: look and work like a spreadsheet; formulas, ranges and charts",
          "timestamp": "2026-12-14T16:53:00+09:00",
          "tree_id": "0ab6d08a850a79bc6eaeacb5efed3f99b6099d80",
          "url": "https://github.com/Verilean/lean-tea/commit/bc0be986df2553139e9a2c6436faeb762b9ba2f2"
        },
        "date": 1797234956873,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2164,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2045,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 138456,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 138772,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 101453,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 163577,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 169347,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 122830,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 232954,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 231967,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "d5fc7155475ca643861f518ea8a318b89e04c4da",
          "message": "Merge pull request #72 from Verilean/fix/security-20261214\n\nSecurity fixes from the 2026-12-14 audit",
          "timestamp": "2026-12-15T09:19:10+09:00",
          "tree_id": "84d1c85834283cf7d9305b3a38fa467f63bbd99d",
          "url": "https://github.com/Verilean/lean-tea/commit/d5fc7155475ca643861f518ea8a318b89e04c4da"
        },
        "date": 1797294140634,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1648,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1601,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1606,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 97504,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 98731,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72133,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116623,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117946,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87465,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 185107,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 184113,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "980d2a1eaf0681121d2986f999b4204342ab45e0",
          "message": "Merge pull request #74 from Verilean/fix/mcp-bridge-ids\n\nMcp.stdioBridge: output follows the message, not the server's answer",
          "timestamp": "2026-12-15T09:19:35+09:00",
          "tree_id": "4429d1826ba2a7a5525d9596b10218974fd8976d",
          "url": "https://github.com/Verilean/lean-tea/commit/980d2a1eaf0681121d2986f999b4204342ab45e0"
        },
        "date": 1797294343198,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1474,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1509,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1475,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 73379,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 76216,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 54733,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 87551,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 87535,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 65490,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 134982,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 140177,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "8f027802fc21d30fc07096326369ee7507829d25",
          "message": "Merge pull request #75 from Verilean/fix/security-b-main-20261214\n\nSecurity fixes B: server limits, tunnel idle, Host check, verified email (to main)",
          "timestamp": "2026-12-15T13:45:08+09:00",
          "tree_id": "e727b99221ab6ed71b14a7ca87ba1e23f6ef99c4",
          "url": "https://github.com/Verilean/lean-tea/commit/8f027802fc21d30fc07096326369ee7507829d25"
        },
        "date": 1797310088667,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1464,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1368,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1382,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 156662,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 163591,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 110453,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 198058,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 198640,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 141090,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 334991,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 334921,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a4d0a4ed879a681836c9cab0cebe817967f0369b",
          "message": "Merge pull request #76 from Verilean/fix/sheet-iframe-focus\n\nSheet: a click inside an iframe takes the focus for the keys typed next",
          "timestamp": "2026-12-15T13:45:24+09:00",
          "tree_id": "467aff2a4ad0cf8c78f2b89654f4079673a2177a",
          "url": "https://github.com/Verilean/lean-tea/commit/a4d0a4ed879a681836c9cab0cebe817967f0369b"
        },
        "date": 1797310286098,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1275,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1292,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1252,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 98757,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 99874,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70848,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 118111,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 118048,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 88504,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 181950,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 184669,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "0748fe3e84b69c218dc229b43a48257817613f74",
          "message": "Merge pull request #77 from Verilean/fix/fastserver-limits\n\nFastServer: connection limit, send timeout, dedicated threads, accept retry",
          "timestamp": "2026-12-15T16:55:50+09:00",
          "tree_id": "78c21d586883c14734eca465d0c2fb327d38db59",
          "url": "https://github.com/Verilean/lean-tea/commit/0748fe3e84b69c218dc229b43a48257817613f74"
        },
        "date": 1797321552734,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1170,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1063,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 75254,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 77022,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 55625,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 88294,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 88937,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 64774,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 142730,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 141354,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "a417791806fdd5598c5491883432c9284917e2a9",
          "message": "Merge pull request #78 from Verilean/feat/diagram-core\n\nDiagram: Mermaid flowcharts edited as text and as a picture (core + editor)",
          "timestamp": "2026-12-16T16:12:54+09:00",
          "tree_id": "43f6e2f3fa73f454b9ac1ff970d83be097967673",
          "url": "https://github.com/Verilean/lean-tea/commit/a417791806fdd5598c5491883432c9284917e2a9"
        },
        "date": 1797405366919,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1375,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1348,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1334,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 101328,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 102172,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72733,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116578,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117811,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 88237,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 184805,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183644,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7caabd7a15a8c0865ba381fd89b14c0e683bcdfc",
          "message": "Merge pull request #79 from Verilean/refactor/diagram-app\n\nDiagram: move the editor's modules out of the library",
          "timestamp": "2026-12-16T16:18:07+09:00",
          "tree_id": "ede7b0c9853069781d5cf28b64b72a9fbda6576f",
          "url": "https://github.com/Verilean/lean-tea/commit/7caabd7a15a8c0865ba381fd89b14c0e683bcdfc"
        },
        "date": 1797405661004,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1742,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1731,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1734,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 135492,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 136718,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 100158,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 158018,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 157253,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 119978,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 236226,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 234630,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "1bfd8091208483d83d97b5d333186180f8c3745a",
          "message": "Merge pull request #80 from Verilean/feat/diagram-icons\n\nDiagram: shape and icon libraries, architecture diagrams, view and output",
          "timestamp": "2026-12-16T16:43:32+09:00",
          "tree_id": "0986c80295f876c284b9aa6176e41d2047467e14",
          "url": "https://github.com/Verilean/lean-tea/commit/1bfd8091208483d83d97b5d333186180f8c3745a"
        },
        "date": 1797407205397,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1275,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1214,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1201,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 99921,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 102375,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73243,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 117705,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117572,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87893,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 183336,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183753,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7153b7d8f1e69eba064bd702bef31af768a254f9",
          "message": "Merge pull request #81 from Verilean/fix/diagram-review2\n\nDiagram: review fixes (queued edits, link styles, architecture group links, copy, export, history)",
          "timestamp": "2026-12-16T17:28:52+09:00",
          "tree_id": "b4cba968b75868fdedbacff7d81e728975950abc",
          "url": "https://github.com/Verilean/lean-tea/commit/7153b7d8f1e69eba064bd702bef31af768a254f9"
        },
        "date": 1797409939427,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1264,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1263,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1263,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 98912,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 99989,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 71318,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116754,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117733,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87512,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 183796,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183329,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "5f136dcbbd88c5acd539df7fbdeba7c5d89672d7",
          "message": "Merge pull request #83 from Verilean/fix/diagram-review3\n\nDiagram: a cut-out link keeps its own style; the clipboard text keeps icons",
          "timestamp": "2026-12-16T19:53:25+09:00",
          "tree_id": "4aa69102e55c78c2a486c5f31bc7b90181faa7ad",
          "url": "https://github.com/Verilean/lean-tea/commit/5f136dcbbd88c5acd539df7fbdeba7c5d89672d7"
        },
        "date": 1797418618396,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1128,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1071,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1074,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 73999,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 74679,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 53447,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 83326,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 85399,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 64572,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 136016,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 133483,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c0266df393cfcf6966dd83947e5202338ac8850f",
          "message": "Merge pull request #82 from Verilean/proxy-route-anyorigin\n\nauth_proxy: anyorigin routes pass other origins on without identity",
          "timestamp": "2026-12-16T19:53:53+09:00",
          "tree_id": "7fcffbd7b77a1613fb0332f7e61b895694953eb0",
          "url": "https://github.com/Verilean/lean-tea/commit/c0266df393cfcf6966dd83947e5202338ac8850f"
        },
        "date": 1797418797220,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1939,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1788,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1819,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 136800,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 135782,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 95485,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 151298,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 158170,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 121534,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 243471,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 242608,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "112b59abfbb702b3fb2be1f2049e655438298b49",
          "message": "Merge pull request #84 from Verilean/fix/diagram-relative-paths\n\nDiagram: relative paths, so the editor can be served under a prefix",
          "timestamp": "2026-12-16T20:41:17+09:00",
          "tree_id": "54a0aa14185219b6e48f0e32f7e550515038eb2a",
          "url": "https://github.com/Verilean/lean-tea/commit/112b59abfbb702b3fb2be1f2049e655438298b49"
        },
        "date": 1797421464057,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1417,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1341,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1344,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 101653,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 102860,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 72950,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 118410,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 118888,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 89595,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 184902,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 184644,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c94355d518c4daaf900ea8e049d1746332775d62",
          "message": "Merge pull request #86 from Verilean/feat/diagram-api-token\n\nDiagram: a token for the page and its API",
          "timestamp": "2026-12-16T23:07:03+09:00",
          "tree_id": "abc094678e5f22ba1b8deccb9e5b7abb1ee1b955",
          "url": "https://github.com/Verilean/lean-tea/commit/c94355d518c4daaf900ea8e049d1746332775d62"
        },
        "date": 1797430236338,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2074,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2175,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2216,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 159722,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 160402,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 106237,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 199341,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 200380,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 138567,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 353654,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 357668,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "74a2dddc3a0b9b96ffe4201b3b2706ea6a94db71",
          "message": "Merge pull request #89 from Verilean/feat/diagram-author\n\nDiagram: the host can name who made a change",
          "timestamp": "2026-12-16T23:21:38+09:00",
          "tree_id": "d6aca3530a0fbe36425a48eb040cb61a85a84b53",
          "url": "https://github.com/Verilean/lean-tea/commit/74a2dddc3a0b9b96ffe4201b3b2706ea6a94db71"
        },
        "date": 1797431097731,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1294,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1197,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1217,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 106788,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 107860,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 71368,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 132941,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 134546,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 93368,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 237568,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 241893,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "96a94cbe26e106275aab699a5a43df6de8afccd5",
          "message": "Merge pull request #92 from Verilean/feat/diagram-nostorage\n\nDiagram: the host chooses the theme",
          "timestamp": "2026-12-16T23:22:32+09:00",
          "tree_id": "e21794f38fb6a0a97d8f3fcf29f3644167d757af",
          "url": "https://github.com/Verilean/lean-tea/commit/96a94cbe26e106275aab699a5a43df6de8afccd5"
        },
        "date": 1797431319750,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2032,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2089,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2089,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 153596,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 155123,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 102080,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 197205,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 196210,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 137595,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 349884,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 347378,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "bde51ecdb2ae1b2f266af1bb031e2780911b8385",
          "message": "Merge pull request #91 from Verilean/feat/diagram-wait-notify\n\nDiagram: a wait for a change sleeps until a save",
          "timestamp": "2026-12-17T00:22:34+09:00",
          "tree_id": "01a5a79e9fd34dae4b98bdf5b0fce789c1314697",
          "url": "https://github.com/Verilean/lean-tea/commit/bde51ecdb2ae1b2f266af1bb031e2780911b8385"
        },
        "date": 1797434751516,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1339,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1266,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1254,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 109257,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 111165,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73865,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 135637,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 135363,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 94583,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 249024,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 251773,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "ca55ff1b5fd90a006299c164175da6cdb3296e2b",
          "message": "Merge pull request #85 from Verilean/feat/diagram-logic-align\n\nDiagram: digital logic symbols, text placement, finer formatting",
          "timestamp": "2026-12-17T00:42:01+09:00",
          "tree_id": "99c36e7ee56e4146ec1f87bb868d31ed1390b740",
          "url": "https://github.com/Verilean/lean-tea/commit/ca55ff1b5fd90a006299c164175da6cdb3296e2b"
        },
        "date": 1797435914628,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1265,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1219,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1193,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 96374,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 101557,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 71080,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116369,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117788,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 88072,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 181895,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 180936,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "f1107a75c3136dab7c299cb9c2ca64eccffcaa65",
          "message": "Merge pull request #88 from Verilean/fix/diagram-revclock\n\nDiagram: revisions stay unique across a restart",
          "timestamp": "2026-12-17T00:42:15+09:00",
          "tree_id": "e2351b421e135ec13db6a84bd07129ea90ad4fd6",
          "url": "https://github.com/Verilean/lean-tea/commit/f1107a75c3136dab7c299cb9c2ca64eccffcaa65"
        },
        "date": 1797436125089,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1262,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1190,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1224,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 100361,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 99433,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 70258,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116951,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117158,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87005,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 184192,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 182741,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "701a31024115d635974cf8fb8143fb88bbdbb26b",
          "message": "Merge pull request #93 from Verilean/feat/diagram-proposals\n\nDiagram: proposals, so an AI's writes can wait for a person",
          "timestamp": "2026-12-17T04:48:27+09:00",
          "tree_id": "01c7fb2ad49d7622a9a099832e94c40692fbe6de",
          "url": "https://github.com/Verilean/lean-tea/commit/701a31024115d635974cf8fb8143fb88bbdbb26b"
        },
        "date": 1797450710704,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2234,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2119,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2147,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 155200,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 154710,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 102684,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 197186,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 198222,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 138169,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 354417,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 349300,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "b53553357d66b13b0b1ea57abcb22cf1e44c829a",
          "message": "Merge pull request #95 from Verilean/feat/diagram-look\n\nDiagram: frames for regions, sized by hand, with an icon by the title (re-land of #90)",
          "timestamp": "2026-12-17T04:49:31+09:00",
          "tree_id": "0a5c6b12b70d97ef4d656f9cbcc61b30567cbaaa",
          "url": "https://github.com/Verilean/lean-tea/commit/b53553357d66b13b0b1ea57abcb22cf1e44c829a"
        },
        "date": 1797450916295,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1162,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1080,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1109,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 73814,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 76724,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 55306,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 87716,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 87907,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 66108,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 131668,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 138947,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "456aeb5cf055d17c30a075293a35bec9d39c082e",
          "message": "Merge pull request #96 from Verilean/fix/diagram-paste-style\n\nDiagram: a pasted box keeps its style and its look",
          "timestamp": "2026-12-17T09:29:46+09:00",
          "tree_id": "e266cbe13d4c785c60e685b7ae031e6f771a79c2",
          "url": "https://github.com/Verilean/lean-tea/commit/456aeb5cf055d17c30a075293a35bec9d39c082e"
        },
        "date": 1797467595259,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1157,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1109,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1118,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 71769,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 75586,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 54461,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 86665,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 86354,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 65203,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 132667,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 136671,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "adfb139400719c76228e86abcb0413fe07a5bff3",
          "message": "Merge pull request #97 from Verilean/feat/leanjs-coverage\n\nLeanJs: template literals, destructuring, spread, try/catch, strict equality, computed keys",
          "timestamp": "2026-12-17T09:30:29+09:00",
          "tree_id": "954738a34d433305682b2b36363d051f0f552c52",
          "url": "https://github.com/Verilean/lean-tea/commit/adfb139400719c76228e86abcb0413fe07a5bff3"
        },
        "date": 1797467776354,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1478,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1467,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1485,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 120951,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 124153,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 87546,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 146915,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 148796,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 110497,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 220832,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 222558,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "dd36add48d0091104d20dc3ebf38b22c90cf1ff7",
          "message": "Merge pull request #98 from Verilean/fix/leanjs-review\n\nLeanJs: review fixes for equality, string conversion and destructuring",
          "timestamp": "2026-12-17T18:15:36+09:00",
          "tree_id": "27b196d0a45bce77e3fd526f91ea7f578da971e2",
          "url": "https://github.com/Verilean/lean-tea/commit/dd36add48d0091104d20dc3ebf38b22c90cf1ff7"
        },
        "date": 1797499134342,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1499,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1471,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1462,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 128820,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 131040,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 87644,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 159241,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 159690,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 112022,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 282727,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 283744,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "52d4f7d99d3f5eea982f1f0be503e8c02d87b069",
          "message": "Merge pull request #100 from Verilean/feat/diagram-proposal-audit\n\nDiagram: proposals keep their outcomes, a stamp that only goes up, and live on disk",
          "timestamp": "2026-12-17T18:15:52+09:00",
          "tree_id": "330dd4c9bb207f6921fe9fbba69dc6a7ec0ffa0d",
          "url": "https://github.com/Verilean/lean-tea/commit/52d4f7d99d3f5eea982f1f0be503e8c02d87b069"
        },
        "date": 1797499335333,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1289,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1252,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1254,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 98409,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 100188,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 69583,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116969,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117375,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87931,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 183257,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 182091,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "d5e06180182eea3c5ef20a3145e987a12ad8fdc6",
          "message": "Merge pull request #102 from Verilean/feat/diagram-list-decided\n\nDiagram: /api/list names every name with proposals or decisions kept",
          "timestamp": "2026-12-18T00:12:01+09:00",
          "tree_id": "b9b2efac33747031c5512313a01a1dca60dad9a8",
          "url": "https://github.com/Verilean/lean-tea/commit/d5e06180182eea3c5ef20a3145e987a12ad8fdc6"
        },
        "date": 1797520510845,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1281,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1287,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1272,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 113421,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 109879,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 84223,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 142955,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 142562,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 107664,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 211851,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 209065,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "393bbae91fa556880e49cc5ee731bae8cfd81cfe",
          "message": "Merge pull request #103 from Verilean/feat/diagram-decided-total\n\nDiagram: count every decision, and say what proposalNames and props promise",
          "timestamp": "2026-12-18T09:51:25+09:00",
          "tree_id": "9fcb86b7aee430bf15a006029f588159b264ad59",
          "url": "https://github.com/Verilean/lean-tea/commit/393bbae91fa556880e49cc5ee731bae8cfd81cfe"
        },
        "date": 1797555299445,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2244,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2180,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2241,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 158560,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 160369,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 106462,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 198277,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 200277,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 138488,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 355922,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 355062,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "2d9bcdf1ccaa9cadc5c7f01724b656fd51ffd92c",
          "message": "Merge pull request #105 from Verilean/feat/diagram-cloud-library\n\nDiagram: cloud symbols, a library that folds, and symbols added from the page",
          "timestamp": "2026-12-19T14:14:35+09:00",
          "tree_id": "a2ee7b78ffae4b056643a9fb7c8d946d4e097941",
          "url": "https://github.com/Verilean/lean-tea/commit/2d9bcdf1ccaa9cadc5c7f01724b656fd51ffd92c"
        },
        "date": 1797657475551,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1240,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1167,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1177,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 89073,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 91527,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 65252,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 105806,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 106524,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 79316,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 168505,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 167710,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "cd67b6e712791c8b1f86bbb138d09d165b25f101",
          "message": "Merge pull request #106 from Verilean/feat/diagram-svg-embed\n\nDiagram: exported SVG carries its text and opens again as a diagram",
          "timestamp": "2026-12-20T14:44:58+09:00",
          "tree_id": "40febfd6e9ac2ec88b226da6050055a01fa49ed5",
          "url": "https://github.com/Verilean/lean-tea/commit/cd67b6e712791c8b1f86bbb138d09d165b25f101"
        },
        "date": 1797746997725,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1377,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1350,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1338,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 111423,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 112599,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 74534,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 136272,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 138697,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 96128,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 249477,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 251253,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "700e9266c766fa56ff569a917a672e47c7822dc6",
          "message": "Merge pull request #107 from Verilean/fix/diagram-svg-import-race\n\nDiagram: Open SVG asks again when the name was made or changed meanwhile",
          "timestamp": "2026-12-20T15:46:48+09:00",
          "tree_id": "ca50f79031e227803e424289921d8fdc60ed9822",
          "url": "https://github.com/Verilean/lean-tea/commit/700e9266c766fa56ff569a917a672e47c7822dc6"
        },
        "date": 1797749430872,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1458,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1399,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1408,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 120676,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 120723,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 87055,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 143778,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 146510,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 109986,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 214732,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 216176,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "5c0645bf4cce10208a4ea2452c6e1411c6270392",
          "message": "Merge pull request #108 from Verilean/chore/lean-v4.37-module\n\nLean v4.37 and the module system (from #104), still building on v4.36",
          "timestamp": "2026-12-20T19:28:50+09:00",
          "tree_id": "58e252c546814822b6bd87de9879c6e7c763be4a",
          "url": "https://github.com/Verilean/lean-tea/commit/5c0645bf4cce10208a4ea2452c6e1411c6270392"
        },
        "date": 1797762727725,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1315,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1284,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1295,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 93163,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 94698,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 61544,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 115533,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 115912,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 80465,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 217103,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 213414,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "f5370625ad9baf8396d9d23630d8b34b1f6e7c76",
          "message": "Merge pull request #110 from Verilean/refactor/http-method-type\n\nHTTP methods are a type, not strings",
          "timestamp": "2026-12-24T19:49:53+09:00",
          "tree_id": "d37ec0c149b81de291670e2f22efc031e5776990",
          "url": "https://github.com/Verilean/lean-tea/commit/f5370625ad9baf8396d9d23630d8b34b1f6e7c76"
        },
        "date": 1798109585948,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1369,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1379,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1343,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 101485,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 102754,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 73673,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116800,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117460,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 87716,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 182648,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 183132,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "3780c9c73456ec5da36a43a9f4be5bb5875bcb6d",
          "message": "Merge pull request #112 from Verilean/feat/http-typed-values\n\nHTTP response statuses are a type, not numbers",
          "timestamp": "2026-12-25T01:53:14+09:00",
          "tree_id": "af4c210b41f4eb7ce12ad904f0a3c3bd594cb5b7",
          "url": "https://github.com/Verilean/lean-tea/commit/3780c9c73456ec5da36a43a9f4be5bb5875bcb6d"
        },
        "date": 1798131392338,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1400,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1338,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1355,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 94601,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 94596,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 61791,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 116615,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 117010,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 81311,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 216390,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 213584,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "41a055ce75cf744f68cd03e535f56856676cb160",
          "message": "Merge pull request #111 from Verilean/feat/typed-schema\n\nderiving Schema: GraphQL SDL and proto3 from Lean types",
          "timestamp": "2026-12-25T02:24:24+09:00",
          "tree_id": "f547388030a764ed50becb4d51edd292fe2dca9f",
          "url": "https://github.com/Verilean/lean-tea/commit/41a055ce75cf744f68cd03e535f56856676cb160"
        },
        "date": 1798133275481,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1130,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1041,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1054,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 74877,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 72456,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 54332,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 85614,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 86071,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 63940,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 137635,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 130985,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "f019d7cb4eb25838b30b169e1406be287430df00",
          "message": "Merge pull request #114 from Verilean/feat/protobuf\n\nderiving Protobuf: the proto3 binary format for Lean types",
          "timestamp": "2026-12-25T05:15:29+09:00",
          "tree_id": "62e85746cf864c6a6b031859738b33c614716e6a",
          "url": "https://github.com/Verilean/lean-tea/commit/f019d7cb4eb25838b30b169e1406be287430df00"
        },
        "date": 1798143548804,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2100,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2199,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2171,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 155806,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 156887,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 102773,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 202084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 201583,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 139026,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 351375,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 359248,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "552714605a11175319be09c1230059c52230a4e9",
          "message": "Merge pull request #113 from Verilean/feat/graphql\n\nGraphQL: queries and mutations over Lean types",
          "timestamp": "2026-12-25T06:44:00+09:00",
          "tree_id": "7ceb9da2ead10392457c689a3468c0c28118ecd0",
          "url": "https://github.com/Verilean/lean-tea/commit/552714605a11175319be09c1230059c52230a4e9"
        },
        "date": 1798148831981,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1337,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1425,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1510,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 123426,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 124082,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 89933,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 150062,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 149969,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 114244,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 221711,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 222031,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "7df3dfcab8f4137689409b6cd61a1498fee2377b",
          "message": "Merge pull request #115 from Verilean/feat/grpc-web\n\ngRPC services over Lean types, served as gRPC-Web",
          "timestamp": "2026-12-25T12:01:04+09:00",
          "tree_id": "9fd261b4d7cf79847455e1aac24cb1497b4ea3cc",
          "url": "https://github.com/Verilean/lean-tea/commit/7df3dfcab8f4137689409b6cd61a1498fee2377b"
        },
        "date": 1798167850899,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1647,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1661,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1676,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 128156,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 127931,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 97277,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 149660,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 148923,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 118871,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 228645,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 230660,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "154809d85a7b765a51509a890b0cf5831a77b984",
          "message": "Merge pull request #116 from Verilean/feat/http-media-type\n\nHttp: a MediaType for Content-Type",
          "timestamp": "2026-12-25T12:02:37+09:00",
          "tree_id": "f257fbd326921bd8a2c44c448efd85a06a885bfa",
          "url": "https://github.com/Verilean/lean-tea/commit/154809d85a7b765a51509a890b0cf5831a77b984"
        },
        "date": 1798168041648,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1512,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1583,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1547,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 125717,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 126101,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 89556,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 147854,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 145911,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 113312,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 220993,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 217746,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "c105dc776fcf2257c97c32daad3c812f73cddf2d",
          "message": "Merge pull request #117 from Verilean/feat/graphql-introspection\n\nGraphQL: introspection",
          "timestamp": "2026-12-25T13:26:12+09:00",
          "tree_id": "d099d4090f45d20e8c7e85fdd9d933f6e95e2f1f",
          "url": "https://github.com/Verilean/lean-tea/commit/c105dc776fcf2257c97c32daad3c812f73cddf2d"
        },
        "date": 1798172988315,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1155,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1093,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 102330,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 102397,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 67125,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 128995,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 129802,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 91059,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 237891,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 239038,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "ccf0f6cf8ead02c6b5e86873dc5dacf7a40d0777",
          "message": "Merge pull request #121 from Verilean/fix/sheet-click-lost\n\nRuntime: keep a click when the page is replaced while the button is down",
          "timestamp": "2026-12-25T13:26:56+09:00",
          "tree_id": "cd5c72cb70830b13e61d6e228f568a0211e61b21",
          "url": "https://github.com/Verilean/lean-tea/commit/ccf0f6cf8ead02c6b5e86873dc5dacf7a40d0777"
        },
        "date": 1798173209674,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 2135,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 2228,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 2176,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 156404,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 156564,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 103403,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 197604,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 198148,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 137601,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 349939,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 348573,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "8054fca3da61e24497d78bcffd36ea287ec305bd",
          "message": "Merge pull request #118 from Verilean/feat/graphql-subscriptions\n\nGraphQL: subscriptions over a WebSocket",
          "timestamp": "2026-12-25T14:06:36+09:00",
          "tree_id": "6b8ab13f4d521a1e6389cd4266fba949b03dd9ee",
          "url": "https://github.com/Verilean/lean-tea/commit/8054fca3da61e24497d78bcffd36ea287ec305bd"
        },
        "date": 1798175421422,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1154,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1135,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1118,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 74951,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 76084,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 53316,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 88285,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 88402,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 66072,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 140662,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 136469,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "34e942eaa99187c1637d495bd449e8f80cd14f0c",
          "message": "Merge pull request #120 from Verilean/feat/graphql-client\n\nGraphQL: a client whose requests are the Lean types",
          "timestamp": "2026-12-25T14:27:01+09:00",
          "tree_id": "2f4de9a7ef6e3d45f774dac422bd81ac6b78dfed",
          "url": "https://github.com/Verilean/lean-tea/commit/34e942eaa99187c1637d495bd449e8f80cd14f0c"
        },
        "date": 1798176636303,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1171,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1087,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1104,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 76511,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 76846,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 53196,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 87137,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 87174,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 65442,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 139879,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 139498,
            "unit": "RPS"
          }
        ]
      },
      {
        "commit": {
          "author": {
            "email": "junjihashimoto@users.noreply.github.com",
            "name": "junji hashimoto",
            "username": "junjihashimoto"
          },
          "committer": {
            "email": "noreply@github.com",
            "name": "GitHub",
            "username": "web-flow"
          },
          "distinct": true,
          "id": "34d0c857560150172851811b24f92f95b3ef0a25",
          "message": "Merge pull request #122 from Verilean/feat/graphql-browser-client\n\nGraphQL: a client for the browser from the same declarations",
          "timestamp": "2026-12-25T21:13:19+09:00",
          "tree_id": "612210842269bcd787d462c59a747c4a5113a501",
          "url": "https://github.com/Verilean/lean-tea/commit/34d0c857560150172851811b24f92f95b3ef0a25"
        },
        "date": 1798201015577,
        "tool": "customBiggerIsBetter",
        "benches": [
          {
            "name": "lean-tea libuv /health",
            "value": 1153,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /json",
            "value": 1093,
            "unit": "RPS"
          },
          {
            "name": "lean-tea libuv /echo",
            "value": 1095,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /health",
            "value": 77007,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /json",
            "value": 77620,
            "unit": "RPS"
          },
          {
            "name": "lean-tea fast /echo",
            "value": 55994,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /health",
            "value": 89095,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /json",
            "value": 88784,
            "unit": "RPS"
          },
          {
            "name": "lean-tea reactor /echo",
            "value": 64075,
            "unit": "RPS"
          },
          {
            "name": "nginx /health",
            "value": 140786,
            "unit": "RPS"
          },
          {
            "name": "nginx /json",
            "value": 141416,
            "unit": "RPS"
          }
        ]
      }
    ]
  }
}