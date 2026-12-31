package com.rehat.rehat_app

import androidx.core.content.FileProvider

/** Subkelas sendiri agar deklarasinya tidak bentrok dengan FileProvider milik plugin. */
class UpdateFileProvider : FileProvider()
