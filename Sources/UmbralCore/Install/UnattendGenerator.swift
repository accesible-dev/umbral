// SPDX-License-Identifier: MIT
import Foundation

/// Datos de la cuenta local que se crea en Windows. Solo existen en memoria
/// y dentro del medio de instalación temporal.
public struct WindowsAccount: Sendable {
    public var userName: String
    public var password: String
    public var computerName: String

    public init(userName: String, password: String, computerName: String) {
        self.userName = userName
        self.password = password
        self.computerName = computerName
    }
}

/// Genera `autounattend.xml` para una instalación de Windows 11 ARM64
/// sin ninguna interacción:
///
/// - Particiona el disco (EFI, MSR, Windows; sin partición de
///   recuperación al final, para que C: se pueda ampliar después).
/// - Omite las comprobaciones de TPM y arranque seguro mediante
///   `HKLM\SYSTEM\Setup\LabConfig` (solo durante la instalación).
/// - Crea una cuenta local, sin cuenta de Microsoft, y omite la
///   configuración inicial (OOBE).
/// - Inicia sesión automáticamente una sola vez para ejecutar los
///   guiones de Umbral (controladores, lector de pantalla, agente).
public struct UnattendGenerator {
    public var config: VMConfiguration
    public var account: WindowsAccount
    public var timeZoneID: String?

    public init(config: VMConfiguration, account: WindowsAccount, timeZoneID: String? = TimeZoneMapper.windowsID()) {
        self.config = config
        self.account = account
        self.timeZoneID = timeZoneID
    }

    /// Escapa texto para incluirlo en XML.
    public static func xmlEscape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }

    private func component(_ name: String, _ body: String) -> String {
        """
            <component name="\(name)" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
        \(body)
            </component>
        """
    }

    private var international: String {
        let lang = Self.xmlEscape(config.windowsLanguage)
        let kb = Self.xmlEscape(config.keyboardLayout)
        return """
                  <InputLocale>\(kb)</InputLocale>
                  <SystemLocale>\(lang)</SystemLocale>
                  <UILanguage>\(lang)</UILanguage>
                  <UserLocale>\(lang)</UserLocale>
        """
    }

    private func runSync(_ commands: [String], element: String = "RunSynchronousCommand", field: String = "Path") -> String {
        commands.enumerated().map { index, cmd in
            """
                      <\(element) wcm:action="add">
                        <Order>\(index + 1)</Order>
                        <\(field)>\(Self.xmlEscape(cmd))</\(field)>
                      </\(element)>
            """
        }.joined(separator: "\n")
    }

    static let specializeCommands: [String] = [
        "reg.exe add HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\OOBE /v BypassNRO /t REG_DWORD /d 1 /f",
        "reg.exe add HKLM\\SOFTWARE\\Policies\\Microsoft\\Windows\\CloudContent /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f"
    ]

    static let labConfigCommands: [String] = [
        "reg.exe add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassTPMCheck /t REG_DWORD /d 1 /f",
        "reg.exe add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassSecureBootCheck /t REG_DWORD /d 1 /f",
        "reg.exe add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassRAMCheck /t REG_DWORD /d 1 /f",
        "reg.exe add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassStorageCheck /t REG_DWORD /d 1 /f",
        "reg.exe add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassCPUCheck /t REG_DWORD /d 1 /f"
    ]

    /// Busca el medio de Umbral en cualquier letra de unidad y ejecuta el
    /// guion del primer inicio de sesión.
    static let firstLogonCommand =
        "cmd.exe /c for %d in (D E F G H I J K L M N O P) do @if exist %d:\\umbral\\firstlogon.ps1 (powershell.exe -NoProfile -ExecutionPolicy Bypass -File %d:\\umbral\\firstlogon.ps1 & exit /b 0)"

    public func makeXML() -> String {
        let user = Self.xmlEscape(account.userName)
        let pass = Self.xmlEscape(account.password)
        let computer = Self.xmlEscape(account.computerName)
        let key = config.edition.genericInstallKey
        let lang = Self.xmlEscape(config.windowsLanguage)
        let peRun = runSync(Self.labConfigCommands)
        let specializeRun = runSync(Self.specializeCommands)
        let firstLogonRun = runSync([Self.firstLogonCommand], element: "SynchronousCommand", field: "CommandLine")
        let tz = timeZoneID.map { "          <TimeZone>\(Self.xmlEscape($0))</TimeZone>\n" } ?? ""

        let windowsPE = component("Microsoft-Windows-International-Core-WinPE", """
                  <SetupUILanguage>
                    <UILanguage>\(lang)</UILanguage>
                  </SetupUILanguage>
        \(international)
        """) + "\n" + component("Microsoft-Windows-Setup", """
                  <DiskConfiguration>
                    <Disk wcm:action="add">
                      <DiskID>0</DiskID>
                      <WillWipeDisk>true</WillWipeDisk>
                      <CreatePartitions>
                        <CreatePartition wcm:action="add">
                          <Order>1</Order>
                          <Type>EFI</Type>
                          <Size>300</Size>
                        </CreatePartition>
                        <CreatePartition wcm:action="add">
                          <Order>2</Order>
                          <Type>MSR</Type>
                          <Size>16</Size>
                        </CreatePartition>
                        <CreatePartition wcm:action="add">
                          <Order>3</Order>
                          <Type>Primary</Type>
                          <Extend>true</Extend>
                        </CreatePartition>
                      </CreatePartitions>
                      <ModifyPartitions>
                        <ModifyPartition wcm:action="add">
                          <Order>1</Order>
                          <PartitionID>1</PartitionID>
                          <Label>System</Label>
                          <Format>FAT32</Format>
                        </ModifyPartition>
                        <ModifyPartition wcm:action="add">
                          <Order>2</Order>
                          <PartitionID>2</PartitionID>
                        </ModifyPartition>
                        <ModifyPartition wcm:action="add">
                          <Order>3</Order>
                          <PartitionID>3</PartitionID>
                          <Label>Windows</Label>
                          <Letter>C</Letter>
                          <Format>NTFS</Format>
                        </ModifyPartition>
                      </ModifyPartitions>
                    </Disk>
                  </DiskConfiguration>
                  <ImageInstall>
                    <OSImage>
                      <InstallTo>
                        <DiskID>0</DiskID>
                        <PartitionID>3</PartitionID>
                      </InstallTo>
                      <Compact>false</Compact>
                    </OSImage>
                  </ImageInstall>
                  <UserData>
                    <ProductKey>
                      <Key>\(key)</Key>
                      <WillShowUI>OnError</WillShowUI>
                    </ProductKey>
                    <AcceptEula>true</AcceptEula>
                  </UserData>
                  <RunSynchronous>
        \(peRun)
                  </RunSynchronous>
        """)

        let specialize = component("Microsoft-Windows-Shell-Setup", """
                  <ComputerName>\(computer)</ComputerName>
        \(tz)
        """) + "\n" + component("Microsoft-Windows-Deployment", """
                  <RunSynchronous>
        \(specializeRun)
                  </RunSynchronous>
        """)

        let oobe = component("Microsoft-Windows-International-Core", international) + "\n" +
            component("Microsoft-Windows-Shell-Setup", """
                  <OOBE>
                    <HideEULAPage>true</HideEULAPage>
                    <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
                    <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
                    <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
                    <HideLocalAccountScreen>true</HideLocalAccountScreen>
                    <ProtectYourPC>3</ProtectYourPC>
                  </OOBE>
                  <UserAccounts>
                    <LocalAccounts>
                      <LocalAccount wcm:action="add">
                        <Name>\(user)</Name>
                        <DisplayName>\(user)</DisplayName>
                        <Group>Administrators</Group>
                        <Password>
                          <Value>\(pass)</Value>
                          <PlainText>true</PlainText>
                        </Password>
                      </LocalAccount>
                    </LocalAccounts>
                  </UserAccounts>
                  <AutoLogon>
                    <Username>\(user)</Username>
                    <Enabled>true</Enabled>
                    <LogonCount>1</LogonCount>
                    <Password>
                      <Value>\(pass)</Value>
                      <PlainText>true</PlainText>
                    </Password>
                  </AutoLogon>
                  <FirstLogonCommands>
        \(firstLogonRun)
                  </FirstLogonCommands>
        \(tz)
        """)

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <!-- Generado por Umbral. Contiene la contraseña de la cuenta local: Umbral lo borra al terminar la instalación. -->
        <unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
          <settings pass="windowsPE">
        \(windowsPE)
          </settings>
          <settings pass="specialize">
        \(specialize)
          </settings>
          <settings pass="oobeSystem">
        \(oobe)
          </settings>
        </unattend>

        """
    }
}
