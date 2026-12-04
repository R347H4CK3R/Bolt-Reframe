# Security boundaries

Don't place model text, third-party files or arbitrary commands in an authority channel. Require typed exact-arg scoped approval; deny unknown tools. Never embed user credentials or pairing records. Do not authorize a model to change permission grants or install executable plugins. Withhold active data migration, network and guest mounting until isolation and recovery checks pass. Keep unsigned QA separate from production, sign through legitimate tools, and test Android/iOS independently. Report vulnerabilities privately to the repository owner before public disclosure.
