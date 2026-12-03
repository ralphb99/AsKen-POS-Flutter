package com.example.asken_pos

import android.accounts.Account
import android.app.Activity
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val ChannelName = "asken_pos/google_drive_picker"
        private const val PickParentFolderMethod = "PickParentFolder"
        private const val PickerRequestCode = 48231
        private const val DriveFileScope = "https://www.googleapis.com/auth/drive.file"
        private const val PickedFileIDsKey = "picked_file_ids"
        private const val FolderMimeType = "application/vnd.google-apps.folder"
    }

    private var PendingPickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(FlutterEngine: FlutterEngine) {
        super.configureFlutterEngine(FlutterEngine)

        MethodChannel(
            FlutterEngine.dartExecutor.binaryMessenger,
            ChannelName,
        ).setMethodCallHandler { Call: MethodCall, Result: MethodChannel.Result ->
            when (Call.method) {
                PickParentFolderMethod -> PickParentFolder(Call, Result)
                else -> Result.notImplemented()
            }
        }
    }

    private fun PickParentFolder(
        Call: MethodCall,
        Result: MethodChannel.Result,
    ) {
        if (PendingPickerResult != null) {
            Result.error(
                "PICKER_IN_PROGRESS",
                "A Google Drive folder picker is already open.",
                null,
            )
            return
        }

        PendingPickerResult = Result
        val RequestedScopes = listOf(Scope(DriveFileScope))
        val RequestBuilder = AuthorizationRequest.builder()
            .setRequestedScopes(RequestedScopes)
            .setOptOutIncludingGrantedScopes(true)
            .setPrompt(AuthorizationRequest.Prompt.CONSENT)
            .addResourceParameter(
                AuthorizationRequest.ResourceParameter.PICKER_OAUTH_TRIGGER,
                "true",
            )
            .addResourceParameter(
                AuthorizationRequest.ResourceParameter.PICKER_MIMETYPES,
                FolderMimeType,
            )
            .addResourceParameter(
                AuthorizationRequest.ResourceParameter.PICKER_ALLOW_MULTIPLE,
                "false",
            )

        val AccountEmail = Call.argument<String>("AccountEmail")?.trim()
        if (!AccountEmail.isNullOrEmpty()) {
            RequestBuilder.setAccount(Account(AccountEmail, "com.google"))
        }

        Identity.getAuthorizationClient(this)
            .authorize(RequestBuilder.build())
            .addOnSuccessListener { AuthorizationResult: AuthorizationResult ->
                if (AuthorizationResult.hasResolution()) {
                    val PendingIntent = AuthorizationResult.getPendingIntent()
                    if (PendingIntent == null) {
                        CompletePickerError(
                            "PICKER_NO_RESOLUTION",
                            "Google did not provide a folder-picker authorization request.",
                        )
                        return@addOnSuccessListener
                    }

                    try {
                        startIntentSenderForResult(
                            PendingIntent.getIntentSender(),
                            PickerRequestCode,
                            null,
                            0,
                            0,
                            0,
                            null,
                        )
                    } catch (CaughtError: Exception) {
                        CompletePickerError(
                            "PICKER_LAUNCH_FAILED",
                            CaughtError.message
                                ?: "Google Drive folder picker could not be opened.",
                        )
                    }
                    return@addOnSuccessListener
                }

                CompletePickerSuccess(AuthorizationResult)
            }
            .addOnFailureListener { CaughtError: Exception ->
                CompletePickerError(
                    "PICKER_AUTHORIZATION_FAILED",
                    CaughtError.message
                        ?: "Google Drive folder authorization failed.",
                )
            }
    }

    override fun onActivityResult(
        RequestCode: Int,
        ResultCode: Int,
        Data: Intent?,
    ) {
        super.onActivityResult(RequestCode, ResultCode, Data)
        if (RequestCode != PickerRequestCode) {
            return
        }

        if (ResultCode != Activity.RESULT_OK || Data == null) {
            CompletePickerCancelled()
            return
        }

        try {
            val AuthorizationResult = Identity
                .getAuthorizationClient(this)
                .getAuthorizationResultFromIntent(Data)
            CompletePickerSuccess(AuthorizationResult)
        } catch (CaughtError: Exception) {
            CompletePickerError(
                "PICKER_RESULT_FAILED",
                CaughtError.message ?: "Google Drive folder selection failed.",
            )
        }
    }

    private fun CompletePickerSuccess(AuthorizationResult: AuthorizationResult) {
        val TokenResponseParams = AuthorizationResult.getTokenResponseParams()
        val PickedFileIDs = TokenResponseParams?.getString(PickedFileIDsKey)
        val FolderID = PickedFileIDs
            ?.split(",")
            ?.firstOrNull { FolderValue: String -> FolderValue.trim().isNotEmpty() }
            ?.trim()

        if (FolderID.isNullOrEmpty()) {
            PendingPickerResult?.success(null)
        } else {
            PendingPickerResult?.success(mapOf("FolderID" to FolderID))
        }
        PendingPickerResult = null
    }

    private fun CompletePickerCancelled() {
        PendingPickerResult?.success(null)
        PendingPickerResult = null
    }

    private fun CompletePickerError(Code: String, Message: String) {
        PendingPickerResult?.error(Code, Message, null)
        PendingPickerResult = null
    }

    override fun onDestroy() {
        CompletePickerError(
            "PICKER_ACTIVITY_DESTROYED",
            "The Google Drive folder picker was closed before a selection was returned.",
        )
        super.onDestroy()
    }
}
