// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface

/**
 * Local-network checks that avoid real interface, hotspot or device names.
 * A usable speaker network is an up, non-loopback interface with a private
 * IPv4 address. This covers hotspot interfaces such as ap0, swlan0, wlan1 and
 * wlan0 as well as ordinary Wi-Fi; cellular interfaces are ignored.
 */
object LocalNetwork {
    private val cellularPrefixes = listOf(
        "rmnet", "ccmni", "pdp", "wwan", "v4-", "clat", "dummy", "tun", "ppp", "ipsec",
    )

    fun hasUsableLocalNetwork(): Boolean = try {
        NetworkInterface.getNetworkInterfaces()?.asSequence()?.any { network ->
            network.isUp &&
                !network.isLoopback &&
                !network.isVirtual &&
                !isCellular(network.name) &&
                network.inetAddresses.asSequence().any { isPrivateIpv4(it) }
        } ?: false
    } catch (error: Exception) {
        HamsLog.warn("wifi", "interface scan failed: ${error.javaClass.simpleName}")
        false
    }

    fun isPrivateIpv4(address: InetAddress): Boolean =
        address is Inet4Address && address.isSiteLocalAddress

    fun isPrivateIpv4(text: String): Boolean = try {
        isPrivateIpv4(InetAddress.getByName(text))
    } catch (error: Exception) {
        HamsLog.warn("wifi", "invalid IPv4 input: ${error.javaClass.simpleName}")
        false
    }

    private fun isCellular(name: String?): Boolean {
        val normalized = name?.lowercase() ?: return false
        return cellularPrefixes.any { normalized.startsWith(it) }
    }
}
